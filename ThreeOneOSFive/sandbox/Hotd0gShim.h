//
//  Hotd0gShim.h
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

#ifndef Hotd0gShim_h
#define Hotd0gShim_h

#import <Foundation/Foundation.h>

void hd_set_logger(void (^log)(NSString *line));

/// Optional carrier bookmark selected from iCloud Drive. When set, the
/// PhotosFileProvider route reuses this real bookmark instead of trying the
/// hardcoded Mobile Documents path. Passing nil clears the override.
void hd_set_carrier_bookmark(NSData *bookmark);

/// Returns 0 when the bookmark is structurally usable as a carrier. A real
/// FileProvider bookmark carries `fp:/...`; a plain local bookmark is accepted
/// and gets a synthetic identifier at forge time. Returns -1 when unusable.
int hd_carrier_bookmark_valid(NSData *bookmark);

/// 0 = no carrier, 1 = real `fp:/...` bookmark, 2 = plain bookmark completed
/// with a synthetic FileProvider identifier.
int hd_carrier_kind(void);

NSDictionary *hd_connect(void);
NSDictionary *hd_grant(NSString *path);         // the bug: resolve a caller bookmark -> scope

NSDictionary *hd_status(NSString *path);
NSDictionary *hd_list(NSString *path);

/// Reads one bounded chunk from a regular file. `maxBytes` must be greater
/// than zero and is clamped to a 32 MiB hard cap, so a caller can never make
/// the shim allocate an unbounded buffer. The reply carries `data`,
/// `bytesRead`, `nextOffset`, `size`, `hasMore` and `capped`; short reads and
/// EINTR are handled internally. Non-regular files are rejected.
NSDictionary *hd_read(NSString *path, unsigned long long offset, unsigned long long maxBytes);

NSDictionary *hd_identity(void);

NSDictionary *hd_fid_grant(NSString *path);     // LocalStorage route, fid=<inode>
NSDictionary *hd_photos_grant(NSString *path);  // PhotosFileProvider route, relative traversal

#endif /* Hotd0gShim_h */

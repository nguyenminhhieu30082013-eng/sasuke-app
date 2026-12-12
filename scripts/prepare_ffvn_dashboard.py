from pathlib import Path
import sys

root = Path(sys.argv[1])
html_path = root / "sasuke_dashboard.html"
swift_path = root / "SasukeDashboardView.swift"
html = html_path.read_text()
import base64
ffvn_icon_path = Path.cwd() / "FFVN.jpg"
if not ffvn_icon_path.is_file():
    raise SystemExit("FFVN.jpg is missing from the repository root.")
ffvn_icon_data = "data:image/jpeg;base64," + base64.b64encode(ffvn_icon_path.read_bytes()).decode("ascii")
swift = swift_path.read_text()

# Move the existing patch workspace from the generic home page to FFVN.
home = html.index('<div class="page show" id="pg-home">')
start = html.index('      <section class="patch-create-panel">', home)
note = '      <div class="patch-source-note glass"><div class="patch-note-icon">⚙</div><div><b>XỬ LÝ THEO SOURCE 3105</b><p>Nút tạo / nhập và áp dụng mở màn hình native của source. Không dùng công tắc giao diện AIM và không tự thay đổi nội dung gói patch.</p></div></div>'
end = html.index(note, start) + len(note)
patch_ui = html[start:end]

if 'data-native-action="restorePatches"' not in patch_ui:
    import_button = '''        </button>
      </section>
      <section class="patch-packages-section">'''
    restore_button = '''        </button>
        <button class="patch-restore-action" type="button" data-native-action="restorePatches">
          <span class="patch-import-icon">↶</span>
          <span><b>KHÔI PHỤC PATCH</b><small>Hoàn tác các patch đang áp dụng bằng biên nhận gốc 3105</small></span>
          <span class="patch-import-arrow">›</span>
        </button>
      </section>
      <section class="patch-packages-section">'''
    if import_button not in patch_ui:
        raise SystemExit("Patch import button insertion point was not found.")
    patch_ui = patch_ui.replace(import_button, restore_button, 1)

html = html[:start] + patch_ui + "\n" + html[end:]
ffvn = '<div class="page" id="pg-ffvn">'
ffvn_end = html.index(
    '      <button class="patch-import-action" type="button" data-native-action="openFreeFire"',
    html.index(ffvn)
)
heading = '''      <div class="patch-head"><p class="patch-kicker">SASUKE · FFVN</p><h2 class="ptitle">QUẢN LÝ PATCH</h2><p class="patch-subtitle">Áp dụng và khôi phục patch bằng bộ xử lý gốc của source 3105.</p></div>
'''
# Patch workspace remains on the home page; FFVN is reserved for file management.

css_anchor = '.patch-import-action b{display:block;font-size:11px;letter-spacing:.5px}.patch-import-action small{display:block;margin-top:4px;color:#f0ddff;font-size:9px;line-height:1.4}.patch-import-arrow{margin-left:auto;font-size:25px}'
css_restore = css_anchor + '''
.patch-restore-action{position:relative;z-index:1;width:100%;display:flex;align-items:center;gap:11px;text-align:left;padding:13px;margin-top:10px;border:1px solid #c084fc88;border-radius:17px;background:linear-gradient(100deg,#32134d,#160b2a);color:#f3e8ff;box-shadow:inset 0 0 16px #a855f722}
.patch-restore-action b{display:block;font-size:11px;letter-spacing:.5px}.patch-restore-action small{display:block;margin-top:4px;color:#d8c1f2;font-size:9px;line-height:1.4}'''
if '.patch-restore-action{' not in html:
    if css_anchor not in html:
        raise SystemExit("Patch action CSS insertion point was not found.")
    html = html.replace(css_anchor, css_restore, 1)
html_path.write_text(html)

# Restore every active receipt through the existing native 3105 patch service.
if 'private func restoreAllPatches()' not in swift:
    marker = '    private func applyPatch(named name: String) {'
    method = r'''    private func restoreAllPatches() {
        installBundledPatches()
        let items = PatchProjectLibrary.load()
        patchStatus = "Đang khôi phục các patch đang áp dụng..."
        Task.detached(priority: .userInitiated) {
            var restoredCount = 0
            var failures: [String] = []
            for item in items {
                guard let project = item.project,
                      let receipt = DevicePatchService.latestReceipt(projectID: project.id) else { continue }
                do {
                    try DevicePatchService.restore(receipt: receipt)
                    restoredCount += 1
                } catch {
                    failures.append(project.name + ": " + error.localizedDescription)
                }
            }
            await MainActor.run {
                if failures.isEmpty {
                    patchStatus = restoredCount > 0
                        ? "✓ Đã khôi phục \(restoredCount) patch."
                        : "Không có patch đang áp dụng để khôi phục."
                } else {
                    patchStatus = "Đã khôi phục \(restoredCount) patch; lỗi: " + failures.joined(separator: "; ")
                }
            }
        }
    }

'''
    if marker not in swift:
        raise SystemExit("Native applyPatch method insertion point was not found.")
    swift = swift.replace(marker, method + marker, 1)

action_marker = '''        case "applyPatch":
            applyPatch(named: payload["name"] as? String ?? "")'''
if 'case "restorePatches":' not in swift:
    if action_marker not in swift:
        raise SystemExit("Native action switch insertion point was not found.")
    swift = swift.replace(action_marker, action_marker + '''
        case "restorePatches":
            restoreAllPatches()''', 1)

allowed_marker = '"refreshPatches", "applyPatch", "openSettings"'
allowed_start = swift.index('let allowed =')
allowed_end = swift.index('guard allowed.contains', allowed_start)
if '"restorePatches"' not in swift[allowed_start:allowed_end]:
    if allowed_marker not in swift:
        raise SystemExit("Native bridge allow-list insertion point was not found.")
    swift = swift.replace(allowed_marker, '"refreshPatches", "applyPatch", "restorePatches", "openSettings"', 1)

swift_path.write_text(swift)
print("FFVN patch workspace moved; native restore-all uses DevicePatchService receipts.")

# Allow importing multiple .3105 packages in one native document-picker session.
patch_view = root / "views" / "PatchProjectsView.swift"
if not patch_view.exists():
    raise SystemExit(f"PatchProjectsView.swift not found: {patch_view}")
patch_source = patch_view.read_text()
old_picker = "allowsMultipleSelection: false,"
if patch_source.count(old_picker) != 1:
    raise SystemExit(f"Expected one patch picker selection flag, found {patch_source.count(old_picker)}")
patch_source = patch_source.replace(old_picker, "allowsMultipleSelection: true,", 1)
old_callback = """if case .success(let urls) = result, let url = urls.first {
                            store.importPackage(at: url)
                        }"""
new_callback = """if case .success(let urls) = result {
                            for url in urls {
                                store.importPackage(at: url)
                            }
                        }"""
if patch_source.count(old_callback) != 1:
    raise SystemExit(f"Expected one single-file patch import callback, found {patch_source.count(old_callback)}")
patch_source = patch_source.replace(old_callback, new_callback, 1)
patch_view.write_text(patch_source)
print("Enabled multi-select .3105 import and imports every selected URL through the original PatchProjectStore.")



# Keep the FFVN navigation focused on the native Free Fire VN file manager.
ffvn_page = '<div class="page" id="pg-ffvn">'
if html.count(ffvn_page) != 1:
    raise SystemExit("Expected exactly one FFVN page.")
ffvn_start = html.index(ffvn_page)
ffvn_body_start = html.index(">", ffvn_start) + 1
next_page = html.find('<div class="page', ffvn_body_start)
if next_page < 0:
    raise SystemExit("Could not locate the page following FFVN.")
ffvn_only_files = f"""
      <section class="ffvn-files-only">
        <div class="ffvn-files-heading">
          <span class="ffvn-files-kicker">SASUKE · FFVN</span>
          <h2>com.garena.ffvn</h2>
          <p>QUẢN LÝ TỆP</p>
        </div>
        <button class="ffvn-files-entry" type="button" data-native-action="openFiles">
          <span class="ffvn-files-entry-icon"><img alt="FFVN" src="{ffvn_icon_data}" /></span>
          <span class="ffvn-files-entry-copy"><b>com.garena.ffvn</b><small>Mở trình quản lý tệp Free Fire VN</small></span>
          <span class="ffvn-files-entry-arrow">›</span>
        </button>
      </section>
"""
html = html[:ffvn_body_start] + ffvn_only_files + html[next_page:]

# Refine the app/admin typography and alignment without changing navigation or native actions.
brand_admin_css = """
<style id="sasuke-brand-admin-refinement">
.ffvn-files-only{padding:18px 14px 24px;display:flex;flex-direction:column;gap:16px}
.ffvn-files-heading{padding:5px 3px 2px}
.ffvn-files-kicker{display:block;color:#c4a0f5;font-size:9px;font-weight:800;letter-spacing:2px;margin-bottom:7px}
.ffvn-files-heading h2{margin:0;color:#fff;font-size:clamp(21px,6vw,27px);font-weight:900;letter-spacing:.35px;line-height:1.12;overflow-wrap:anywhere}
.ffvn-files-heading p{margin:7px 0 0;color:#cbb5e7;font-size:10px;font-weight:800;letter-spacing:1.7px}
.ffvn-files-entry{width:100%;min-height:72px;display:flex;align-items:center;gap:13px;padding:14px;border:1px solid #a855f777;border-radius:18px;background:linear-gradient(115deg,#32134d,#170c2b 75%);color:#fff;text-align:left;box-shadow:0 8px 24px #08030f55,inset 0 0 18px #a855f71c}
.ffvn-files-entry-icon{width:40px;height:40px;flex:0 0 40px;display:grid;place-items:center;border-radius:13px;background:#a855f72b;color:#e9d5ff;font-size:22px}.ffvn-files-entry-icon img{width:40px;height:40px;object-fit:cover;border-radius:12px;display:block}
.ffvn-files-entry-copy{min-width:0;display:flex;flex-direction:column;gap:5px}
.ffvn-files-entry-copy b{font-size:12px;font-weight:850;letter-spacing:.2px;overflow-wrap:anywhere}
.ffvn-files-entry-copy small{font-size:10px;line-height:1.35;color:#d8c5eb}
.ffvn-files-entry-arrow{margin-left:auto;font-size:25px;color:#d8b4fe}
:is(.brand,.app-brand,.brand-title,.app-title,.logo-title,.topbar-title,.header-title){min-width:0;max-width:100%;line-height:1.12;letter-spacing:.35px;font-weight:900;overflow-wrap:anywhere}
:is(.brand,.app-brand) :is(h1,h2,.title,.name){font-size:clamp(18px,5vw,23px);line-height:1.12;letter-spacing:.45px;font-weight:900}
:is(.admin-name,.profile-name,.user-name,.admin-title,.admin-label,.profile-admin){max-width:100%;line-height:1.25;letter-spacing:.15px;font-weight:750;overflow-wrap:anywhere;word-break:break-word}
:is(.admin-card,.admin-info,.profile-admin,.admin-panel){min-width:0;gap:8px;align-items:center}
</style>
"""
if 'id="sasuke-brand-admin-refinement"' not in html:
    if "</head>" not in html:
        raise SystemExit("Could not find </head> to add brand/admin layout styles.")
    html = html.replace("</head>", brand_admin_css + "\n</head>", 1)
html_path.write_text(html)
print("FFVN now displays only the com.garena.ffvn native file-manager entry; refined app/admin typography and layout.")


# Ensure bundled patch packages from the uploaded SASUKE source archive reach the
# repository-level Patches directory used by the IPA packaging workflow.
import shutil
repo_root = Path.cwd()
patch_candidates = [
    p for p in repo_root.rglob("Patches")
    if p.is_dir()
    and ".git" not in p.parts
    and p.resolve() != (root / "Patches").resolve()
    and any(p.glob("*.3105"))
]
if patch_candidates:
    source_patches = max(patch_candidates, key=lambda p: sum(1 for _ in p.glob("*.3105")))
    destination_patches = repo_root / "Patches"
    destination_patches.mkdir(parents=True, exist_ok=True)
    copied = 0
    for package in source_patches.glob("*.3105"):
        shutil.copy2(package, destination_patches / package.name)
        copied += 1
    print(f"Copied {copied} .3105 patch package(s) from {source_patches} to {destination_patches}.")
else:
    print("WARNING: no .3105 packages found in extracted source archive; patch bundle will be empty.")


# Final SASUKE layout pass: keep the home screen focused on the three patch packages.
html = html_path.read_text()
swift = swift_path.read_text()

home_start = html.index('<div class="page show" id="pg-home">')
next_page = html.find('<div class="page', home_start + 1)
if next_page < 0:
    raise SystemExit("Could not locate the page after the home dashboard.")
note_marker = '<div class="patch-source-note glass">'
note_start = html.find(note_marker, home_start, next_page)
if note_start >= 0:
    note_close = html.find('</div></div>', note_start, next_page)
    if note_close >= 0:
        note_close += len('</div></div>')
        home_close = html.rfind('</div>', note_close, next_page)
        if home_close < 0:
            raise SystemExit("Could not locate the home page closing tag.")
        html = html[:note_start] + '\n    </div>\n\n    ' + html[next_page:]
else:
    # Fallback: remove only content after the patch package section, keeping its cards.
    packages = html.find('<section class="patch-packages-section">', home_start, next_page)
    packages_end = html.find('</section>', packages) if packages >= 0 else -1
    if packages_end >= 0:
        home_close = html.rfind('</div>', packages_end, next_page)
        html = html[:packages_end + len('</section>')] + '\n    </div>\n\n    ' + html[next_page:]

# Rename only the FFVN navigation item; page/action identifiers remain stable.
import re
nav_patterns = [
    re.compile(r'(<(?:button|a)[^>]*(?:data-tab|data-page|data-target|onclick)[^>]*(?:ffvn)[^>]*>)([\s\S]*?)(</(?:button|a)>)', re.I),
    re.compile(r'(<(?:button|a)[^>]*(?:data-tab|data-page|data-target|onclick)[^>]*>)([\s\S]*?)(</(?:button|a)>)', re.I),
]
for pattern in nav_patterns:
    def rename_ffvn(match):
        body = match.group(2)
        if re.search(r'FFVN', body, re.I):
            return match.group(1) + re.sub(r'FFVN', 'Tệp', body, flags=re.I) + match.group(3)
        return match.group(0)
    updated = pattern.sub(rename_ffvn, html)
    if updated != html:
        html = updated
        break

# Add the .3105 import/export manager directly beneath com.garena.ffvn, same width.
file_entry_end = html.find('</button>', html.find('class="ffvn-files-entry"'))
if file_entry_end < 0:
    raise SystemExit("FFVN file-manager card was not found.")
file_entry_end += len('</button>')
if 'class="ffvn-patch-manager"' not in html:
    manager = '''
        <button class="ffvn-patch-manager" type="button" data-native-action="openPatches">
          <span class="ffvn-patch-manager-icon">⇄</span>
          <span class="ffvn-patch-manager-copy"><b>QUẢN LÝ GÓI PATCH</b><small>Nhập / xuất các gói patch .3105</small></span>
          <span class="ffvn-files-entry-arrow">›</span>
        </button>'''
    html = html[:file_entry_end] + manager + html[file_entry_end:]

# Replace the profile page body with the requested admin/device information.
account_start = html.find('<div class="page" id="pg-account">')
if account_start < 0:
    raise SystemExit("Profile page pg-account was not found.")
account_body_start = html.find('>', account_start) + 1
account_end = html.find('<div class="page', account_body_start)
if account_end < 0:
    raise SystemExit("Could not locate the page following the profile.")
account_close = html.rfind('</div>', account_body_start, account_end)
profile = '''
      <div class="sasuke-profile-head">
        <div><span class="profile-kicker">ADMIN APP</span><h2>SASUKE</h2><b class="profile-admin-name">𝑻𝒊𝒏𝒉𝑩𝒂𝒕𝑳𝒖𝒄🪽</b></div>
        <button class="profile-logout" type="button" data-native-action="logoutKey">ĐĂNG XUẤT KEY</button>
      </div>
      <div class="glass list sasuke-profile-list">
        <div class="row"><span>Phiên bản iOS<small>Phiên bản hệ điều hành thiết bị</small></span><b id="profile-ios-version">Đang kiểm tra…</b></div>
        <div class="row"><span>Tương thích iOS<small>Phiên bản triển khai tối thiểu iOS 16.0</small></span><b class="compat-status">iOS 16 trở lên</b></div>
        <div class="row"><span>Zalo Dev Mờ TịnhVN<small>Liên kết hỗ trợ và nhà phát triển</small></span><button class="zalo-btn" type="button" data-native-action="openZalo" aria-label="Mở Zalo Dev Mờ TịnhVN" title="Mở Zalo"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 5.5A2.5 2.5 0 0 1 6.5 3h11A2.5 2.5 0 0 1 20 5.5v8a2.5 2.5 0 0 1-2.5 2.5h-5l-4.8 4v-4H6.5A2.5 2.5 0 0 1 4 13.5z"/><path d="M8 8.5h8M8 11.5h5"/></svg></button></div>
      </div>
'''
html = html[:account_body_start] + profile + '\n    </div>\n\n    ' + html[account_end:]

# Use FFVN.jpg as the visual identity for each patch card; the two home actions are ON/OFF.
if 'id="sasuke-final-layout"' not in html:
    final_css = f'''
<style id="sasuke-final-layout">
.ffvn-files-only{{display:flex;flex-direction:column;gap:12px}}
.ffvn-files-entry,.ffvn-patch-manager{{width:100%;min-height:74px;box-sizing:border-box}}
.ffvn-patch-manager{{display:flex;align-items:center;gap:13px;padding:14px;border:1px solid #a855f777;border-radius:18px;background:linear-gradient(115deg,#32134d,#170c2b 75%);color:#fff;text-align:left;box-shadow:0 8px 24px #08030f55,inset 0 0 18px #a855f71c;margin-top:0}}
.ffvn-patch-manager-icon{{width:40px;height:40px;flex:0 0 40px;display:grid;place-items:center;border-radius:13px;background:#a855f72b;color:#e9d5ff;font-size:24px}}
.ffvn-patch-manager-copy{{min-width:0;display:flex;flex-direction:column;gap:5px}}
.ffvn-patch-manager-copy b{{font-size:12px;font-weight:850;letter-spacing:.2px}}
.ffvn-patch-manager-copy small{{font-size:10px;line-height:1.35;color:#d8c5eb}}
.patch-file-icon{{background-image:url("{ffvn_icon_data}");background-size:cover;background-position:center;border-radius:12px}}
.patch-file-icon>*{{display:none!important}}
.patch-import-action b{{font-size:12px}}.patch-restore-action b{{font-size:12px}}
.sasuke-profile-head{{display:flex;align-items:flex-start;justify-content:space-between;gap:12px;padding:16px 14px 18px;margin-bottom:14px;border:1px solid #a855f766;border-radius:20px;background:linear-gradient(125deg,#32134d,#130a24);box-shadow:inset 0 0 18px #a855f71b}}
.profile-kicker{{display:block;color:#c4a0f5;font-size:9px;font-weight:850;letter-spacing:2px;margin-bottom:5px}}
.sasuke-profile-head h2{{margin:0;color:#fff;font-size:clamp(22px,6vw,27px);font-weight:950;letter-spacing:.5px;line-height:1.08}}
.profile-admin-name{{display:block;margin-top:7px;color:#ead8ff;font-size:13px;font-weight:750;letter-spacing:.15px;overflow-wrap:anywhere}}
.profile-logout{{flex:0 0 auto;padding:10px 11px;border:1px solid #f0abfc99;border-radius:12px;background:linear-gradient(120deg,#8b2be2,#5b21b6);color:#fff;font-size:9px;font-weight:900;letter-spacing:.35px}}
.sasuke-profile-list .row{{gap:10px;font-size:12px}}.sasuke-profile-list .row>b{{font-size:11px;text-align:right;color:#f3e8ff}}
.compat-status{{color:#c4b5fd!important}}
@media (prefers-reduced-motion: reduce){{*,*::before,*::after{{animation-duration:.01ms!important;animation-iteration-count:1!important;scroll-behavior:auto!important;transition-duration:.01ms!important}}}}
</style>
<script id="sasuke-profile-device-info">
document.addEventListener('DOMContentLoaded',function(){{
 const node=document.getElementById('profile-ios-version');
 if(node){{
  const ua=navigator.userAgent||'';
  const m=ua.match(/(?:iPhone|iPad|iPod).*?OS\\s([0-9_]+)/i);
  node.textContent=m?'iOS '+m[1].replace(/_/g,'.'):'iOS (không xác định)';
 }}
}});
</script>
'''
    html = html.replace('</head>', final_css + '\n</head>', 1)

# Wire logout to the existing native key/session vault and return to the login gate.
if 'case "logoutKey":' not in swift:
    marker = '        case "openFiles", "openFreeFire":'
    if marker not in swift:
        raise SystemExit("Native action insertion point for key logout was not found.")
    swift = swift.replace(marker, '''        case "logoutKey":
            SASUKENativeSessionVault.clear()
            isAuthorized = false
        case "openFiles", "openFreeFire":''', 1)
allowed_start = swift.find('let allowed =')
allowed_end = swift.find('guard allowed.contains', allowed_start)
if allowed_start < 0 or allowed_end < 0:
    raise SystemExit("Could not locate native bridge allow-list for key logout.")
if '"logoutKey"' not in swift[allowed_start:allowed_end]:
    swift = swift[:allowed_end].rstrip() + "\n            " + swift[allowed_end:].lstrip()
    swift = swift.replace('"openZalo"]', '"openZalo", "logoutKey"]', 1)

html_path.write_text(html)
swift_path.write_text(swift)
print("Applied final layout: home patch-only, FFVN/Tệp with .3105 manager, profile device details and native key logout.")


# Build #267 follow-up: make each bundled .3105 package independently switchable.
html = html_path.read_text()
swift = swift_path.read_text()

# The earlier FFVN page splice omitted its closing tag, nesting the profile page
# inside FFVN. Close FFVN before pg-account so the bottom navigation can display it.
ffvn_open = html.find('<div class="page" id="pg-ffvn">')
account_open = html.find('<div class="page" id="pg-account">')
if ffvn_open >= 0 and account_open > ffvn_open:
    between = html[ffvn_open:account_open]
    if not between.rstrip().endswith('</div>'):
        html = html[:account_open] + '    </div>\n\n    ' + html[account_open:]

# Correctly rename the actual bottom navigation button without changing its page ID.
html, nav_changes = re.subn(
    r'(<button class="nv" type="button" data-pg="ffvn"[^>]*>[\s\S]*?<span>)FFVN(</span>)',
    r'\1Tệp\2',
    html,
    count=1
)

# Individual toggle OFF action restores only the selected package receipt.
if 'private func restorePatch(named name: String)' not in swift:
    marker = '    private func applyPatch(named name: String) {'
    method = r'''    private func restorePatch(named name: String) {
        installBundledPatches()
        let items = PatchProjectLibrary.load()
        guard let project = items.first(where: {
            let projectName = $0.project?.name ?? ""
            return projectName == name || projectName + ".3105" == name
        })?.project else {
            patchStatus = "Không tìm thấy gói patch: " + name
            return
        }
        guard let receipt = DevicePatchService.latestReceipt(projectID: project.id) else {
            patchStatus = project.name + " chưa được bật."
            return
        }
        patchStatus = "Đang tắt " + project.name + "..."
        Task.detached(priority: .userInitiated) {
            do {
                try DevicePatchService.restore(receipt: receipt)
                await MainActor.run {
                    patchStatus = "✓ Đã tắt " + project.name + "."
                }
            } catch {
                await MainActor.run {
                    patchStatus = "Không thể tắt " + project.name + ": " + error.localizedDescription
                }
            }
        }
    }

'''
    if marker not in swift:
        raise SystemExit("Could not locate applyPatch method for individual restore insertion.")
    swift = swift.replace(marker, method + marker, 1)

if 'case "restorePatch":' not in swift:
    marker = '        case "restorePatches":\n            restoreAllPatches()'
    if marker not in swift:
        raise SystemExit("Could not locate restorePatches native action.")
    swift = swift.replace(
        marker,
        marker + '\n        case "restorePatch":\n            restorePatch(named: payload["name"] as? String ?? "")',
        1
    )

allowed_start = swift.find('let allowed =')
allowed_end = swift.find('guard allowed.contains', allowed_start)
if allowed_start < 0 or allowed_end < 0:
    raise SystemExit("Could not locate native bridge allow-list.")
allowed = swift[allowed_start:allowed_end]
if '"restorePatch"' not in allowed:
    if '"restorePatches"' in allowed:
        allowed = allowed.replace('"restorePatches"', '"restorePatches", "restorePatch"', 1)
    elif '"applyPatch"' in allowed:
        allowed = allowed.replace('"applyPatch"', '"applyPatch", "restorePatch"', 1)
    else:
        raise SystemExit("Could not locate patch actions in native allow-list.")
    swift = swift[:allowed_start] + allowed + swift[allowed_end:]

# Replace the one-shot APPLY button with an independent ON/OFF switch per package.
render_pattern = re.compile(
    r'function renderPatchList\(items\)\{[\s\S]*?\n\}\nfunction refreshPatchList\(\)',
    re.M
)
render_replacement = r'''const patchToggleState = (() => {
 try { return JSON.parse(localStorage.getItem('sasuke.patch.toggles') || '{}') || {}; }
 catch (_) { return {}; }
})();
function savePatchToggleState() {
 try { localStorage.setItem('sasuke.patch.toggles', JSON.stringify(patchToggleState)); } catch (_) {}
}
function renderPatchList(items){
 const list=$('#patch-list'),count=$('#patch-count');if(!list)return;
 const patches=Array.isArray(items)?items.filter(x=>x&&typeof x.name==='string'&&x.name.toLowerCase().endsWith('.3105')):[];
 if(count)count.textContent=String(patches.length);
 if(!patches.length){list.innerHTML='<div class="glass patch-empty"><div class="patch-empty-icon">◈</div><h3>CHƯA CÓ GÓI PATCH</h3><p>Các gói .3105 được tích hợp sẵn trong ứng dụng khi ký và cài đặt.</p></div>';return;}
 list.innerHTML=patches.map(p=>{
  const enabled=patchToggleState[p.name]===true;
  return '<article class="patch-card"><div class="patch-file-icon">◈</div><div class="patch-info"><h3>'+escapePatchText(p.displayName||p.name.replace(/\.3105$/i,''))+'</h3><p>'+escapePatchText(p.name)+'</p><div class="patch-meta"><span class="patch-dot"></span>ĐÃ CÓ TRONG THƯ VIỆN 3105</div></div><button class="patch-toggle '+(enabled?'is-on':'')+'" type="button" data-patch-toggle data-patch-name="'+escapePatchText(p.name)+'" aria-pressed="'+String(enabled)+'"><span class="patch-toggle-track"><i></i></span><b>'+(enabled?'ĐANG BẬT':'ĐANG TẮT')+'</b></button></article>';
 }).join('');
}
document.addEventListener('click',function(event){
 const button=event.target.closest('[data-patch-toggle]');
 if(!button)return;
 const name=button.getAttribute('data-patch-name');
 if(!name)return;
 const enabled=patchToggleState[name]===true;
 const next=!enabled;
 patchToggleState[name]=next;
 savePatchToggleState();
 button.classList.toggle('is-on',next);
 button.setAttribute('aria-pressed',String(next));
 const label=button.querySelector('b');
 if(label)label.textContent=next?'ĐANG BẬT':'ĐANG TẮT';
 invokeNative(next?'applyPatch':'restorePatch',{name});
 toast(next?'Đang bật '+name+'...':'Đang tắt '+name+'...');
});
function refreshPatchList()'''
html, render_changes = render_pattern.subn(render_replacement, html, count=1)
if render_changes != 1:
    raise SystemExit("Could not replace the patch list renderer with ON/OFF controls.")

toggle_css = r'''
<style id="sasuke-patch-toggle-profile">
.patch-toggle{flex:0 0 auto;min-width:84px;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:5px;padding:7px 8px;border:1px solid #a78bfa77;border-radius:13px;background:#241334;color:#d8c5eb;font-size:8px;font-weight:900;letter-spacing:.35px}
.patch-toggle-track{width:38px;height:21px;display:block;position:relative;border-radius:99px;background:#51415f;box-shadow:inset 0 1px 3px #0008;transition:background .18s ease}
.patch-toggle-track i{position:absolute;left:2px;top:2px;width:17px;height:17px;border-radius:50%;background:#f3e8ff;box-shadow:0 1px 4px #0008;transition:transform .18s ease}
.patch-toggle.is-on{border-color:#c084fc;background:linear-gradient(135deg,#3b1760,#25103d);color:#f3e8ff}
.patch-toggle.is-on .patch-toggle-track{background:#9333ea;box-shadow:0 0 10px #a855f788}
.patch-toggle.is-on .patch-toggle-track i{transform:translateX(17px);background:#fff}
#pg-account{width:100%;box-sizing:border-box;padding:16px 14px 28px;overflow-y:auto}
#pg-account .sasuke-profile-head{width:100%;box-sizing:border-box;display:flex!important;align-items:center;justify-content:space-between;gap:12px;padding:17px 14px;margin:0 0 14px;border:1px solid #a855f777;border-radius:20px;background:linear-gradient(125deg,#32134d,#130a24);box-shadow:inset 0 0 18px #a855f71b}
#pg-account .sasuke-profile-head h2{margin:0;color:#fff;font-size:clamp(23px,6vw,28px);font-weight:950;letter-spacing:.6px;line-height:1.1}
#pg-account .profile-admin-name{display:block;margin-top:7px;color:#ead8ff;font-size:13px;font-weight:800;line-height:1.3;overflow-wrap:anywhere}
#pg-account .profile-logout{max-width:112px;white-space:normal;line-height:1.25;padding:10px;border:1px solid #f0abfc99;border-radius:12px;background:linear-gradient(120deg,#8b2be2,#5b21b6);color:#fff;font-size:9px;font-weight:900}
#pg-account .sasuke-profile-list{display:block!important;width:100%;box-sizing:border-box;overflow:hidden;border:1px solid #a855f766;border-radius:18px;background:linear-gradient(135deg,#211033,#12091f)}
#pg-account .sasuke-profile-list .row{display:flex!important;align-items:center;justify-content:space-between;gap:12px;min-height:58px;padding:12px 14px;border-bottom:1px solid #a855f733;color:#f3e8ff;font-size:12px}
#pg-account .sasuke-profile-list .row:last-child{border-bottom:0}
#pg-account .sasuke-profile-list .row>span{display:flex;flex-direction:column;gap:5px;min-width:0}
#pg-account .sasuke-profile-list .row small{color:#cbb5e7;font-size:10px;line-height:1.4}
#pg-account .sasuke-profile-list .row>b{flex:0 0 auto;color:#f3e8ff;font-size:11px;text-align:right}
#pg-account .compat-status{color:#c4b5fd!important}
@media(max-width:360px){.patch-toggle{min-width:72px;padding:6px}.patch-card{gap:9px;padding:12px 10px}.patch-file-icon{width:40px;height:40px;flex-basis:40px}}
@media(prefers-reduced-motion:reduce){.patch-toggle-track,.patch-toggle-track i{transition:none}}
</style>
'''
if 'id="sasuke-patch-toggle-profile"' not in html:
    if '</head>' not in html:
        raise SystemExit("Could not locate HTML head for patch/profile styles.")
    html = html.replace('</head>', toggle_css + '\n</head>', 1)

html_path.write_text(html)
swift_path.write_text(swift)
print("Build #267 base restored; added independent patch ON/OFF actions and fixed the nested profile page.")

# Final device-info and welcome-screen correction.
# UIDevice.current.systemVersion is already sent by the native SwiftUI bridge;
# consume that value in the profile rather than parsing a browser User-Agent.
html = html_path.read_text()
import re

# Remove obsolete marketing/patch-application copy if it exists in this source.
for obsolete in (
    "SASUKE · SOURCE 3105",
    "SASUKE • SOURCE 3105",
    "ÁP DỤNG PATCH · FFVN",
    "ÁP DỤNG PATCH • FFVN",
    "Tạo, nhập, quản lý và áp dụng các gói patch bằng bộ xử lý gốc 3105.",
):
    html = html.replace(obsolete, "")

# The header's animated eye and the extra success label/icon beside KEY TIME
# are not part of the requested compact title/countdown layout.
html = html.replace('<div class="eye sgslot"></div>', '')
html = re.sub(r'<span class="key-status">[\s\S]*?</span>', '', html, count=1)
html = re.sub(r'<svg style="color:\s*#[0-9a-fA-F]+">\s*<use href="#i-crown"\s*/>\s*</svg>', '', html, count=1)

# Replace the old browser-derived iOS detector with the native state bridge.
html = re.sub(
    r'<script id="sasuke-profile-device-info">[\s\S]*?</script>',
    '',
    html,
    count=1,
    flags=re.I
)
native_state_marker = "window.sasukeUpdateNativeState=function(data){\n  data=data||{};"
native_state_replacement = """window.sasukeUpdateNativeState=function(data){
  data=data||{};
  const profileIOS=$('#profile-ios-version');
  if(profileIOS){
    profileIOS.textContent=data.iosVersion ? 'iOS '+String(data.iosVersion) : 'Không đọc được phiên bản iOS';
  }"""
if native_state_marker not in html:
    raise SystemExit("Native dashboard state function was not found; refusing to use a User-Agent fallback.")
html = html.replace(native_state_marker, native_state_replacement, 1)

# Add the exact requested welcome text at the top of Home while preserving
# the three bundled patch cards and their existing ON/OFF controls.
welcome = """      <section class="sasuke-welcome-panel">
        <span class="sasuke-welcome-kicker">SASUKE</span>
        <h2 class="sasuke-welcome-title">Chào mừng trở lại</h2>
        <p class="sasuke-welcome-subtitle">Xác Thực Key Thành Công</p>
      </section>
"""
home_marker = '<div class="page show" id="pg-home">'
if home_marker not in html:
    raise SystemExit("Home page anchor was not found.")
if 'class="sasuke-welcome-panel"' not in html:
    html = html.replace(home_marker, home_marker + "\n" + welcome, 1)

final_ui_css = r'''
<style id="sasuke-final-requested-ui">
.sasuke-welcome-panel{
  position:relative;overflow:hidden;margin:8px 0 18px;padding:19px 17px 18px;
  border:1px solid rgba(192,132,252,.55);border-radius:22px;
  background:linear-gradient(125deg,rgba(63,22,96,.94),rgba(20,8,39,.94) 72%);
  box-shadow:inset 0 0 22px rgba(168,85,247,.13),0 8px 26px rgba(0,0,0,.24);
  animation:sasukeWelcomeIn .72s cubic-bezier(.2,.7,.2,1) both,sasukeWelcomeGlow 4.2s ease-in-out infinite;
}
.sasuke-welcome-panel:after{
  content:"";position:absolute;width:120px;height:120px;right:-42px;top:-58px;border-radius:50%;
  background:rgba(168,85,247,.25);filter:blur(24px);pointer-events:none;
}
.sasuke-welcome-kicker{display:block;color:#d8b4fe;font-size:9px;font-weight:900;letter-spacing:3px;margin-bottom:8px}
.sasuke-welcome-title{position:relative;z-index:1;margin:0;color:#fff;font-size:clamp(22px,6vw,28px);font-weight:850;line-height:1.18;letter-spacing:.1px;text-shadow:0 0 16px rgba(192,132,252,.35)}
.sasuke-welcome-subtitle{position:relative;z-index:1;margin:7px 0 0;color:#d9c4f4;font-size:11px;font-weight:700;letter-spacing:.55px}
@keyframes sasukeWelcomeGlow{0%,100%{box-shadow:inset 0 0 22px rgba(168,85,247,.13),0 8px 26px rgba(0,0,0,.24)}50%{box-shadow:inset 0 0 28px rgba(168,85,247,.24),0 8px 30px rgba(147,51,234,.18)}}
@keyframes sasukeInterfacePulse{0%,100%{filter:brightness(1)}50%{filter:brightness(1.055)}}
.app .hdr{animation:sasukePageEnter .55s ease both,sasukeInterfacePulse 5s ease-in-out infinite}
.app .tabs{animation:sasukePageEnter .62s ease both}
.app .page.show .item,.app .page.show .patch-card,.app .page.show .glass,.app .page.show .row,
.app .page.show .ffvn-files-entry,.app .page.show .ffvn-patch-manager,.app .page.show .sasuke-profile-head{
  animation:sasukePageEnter .5s ease both,sasukeSoftGlow 4.5s ease-in-out infinite;
}
.app .btn,.app .patch-toggle,.app .profile-logout,.app .patch-refresh{animation:sasukeSoftGlow 3.8s ease-in-out infinite}
.app .nav{animation:sasukePageEnter .6s ease both}
@media(prefers-reduced-motion:reduce){
 .sasuke-welcome-panel,.app .hdr,.app .tabs,.app .page.show .item,.app .page.show .patch-card,
 .app .page.show .glass,.app .page.show .row,.app .page.show .ffvn-files-entry,
 .app .page.show .ffvn-patch-manager,.app .page.show .sasuke-profile-head,
 .app .btn,.app .patch-toggle,.app .profile-logout,.app .patch-refresh,.app .nav{
  animation:none!important;
 }
}
</style>
'''
if 'id="sasuke-final-requested-ui"' not in html:
    html = html.replace('</head>', final_ui_css + '\n</head>', 1)

# Fail the build if the stale User-Agent detector or obsolete KEY TIME status
# reappears, and ensure the native profile field is actually wired.
if 'sasuke-profile-device-info' in html or 'navigator.userAgent' in html:
    raise SystemExit("Stale User-Agent based iOS detector remains in dashboard.")
if 'id="profile-ios-version"' not in html or "const profileIOS=$('#profile-ios-version')" not in html:
    raise SystemExit("Native iOS version is not connected to the profile display.")
if 'class="key-status"' in html:
    raise SystemExit("Obsolete KEY TIME success caption remains in dashboard.")

html_path.write_text(html)
print("Applied requested welcome panel, removed obsolete KEY TIME status/eye, and wired profile iOS version to native UIDevice.systemVersion.")



# Make the native KEY verification response the source of truth for KEY TIME.
try:
    # The Worker response may encode expiry as Unix seconds/milliseconds or ISO text,
    # and may nest it under data/result/license/record/payload.
    content_view = root / "ContentView.swift"
    if not content_view.is_file():
        raise SystemExit("ContentView.swift was not found for the KEY TIME synchronization fix.")
    key_source = content_view.read_text()
    
    old_activate = """            let token = try await requestNativeSession(key: key, deviceID: deviceID)
                guard SASUKEKeychain.save(key),
                      SASUKEKeychain.saveDeviceID(deviceID),
                      SASUKEKeychain.saveSessionToken(token) else {
                    throw NSError(domain: "SASUKEKeychain", code: 1)
                }
                keyExpiry = fallbackExpiry
                if let fallbackExpiry {
                    UserDefaults.standard.set(fallbackExpiry.timeIntervalSince1970, forKey: "sasuke.key.expiry")
                }"""
    new_activate = """            let session = try await requestNativeSession(key: key, deviceID: deviceID)
                guard SASUKEKeychain.save(key),
                      SASUKEKeychain.saveDeviceID(deviceID),
                      SASUKEKeychain.saveSessionToken(session.token) else {
                    throw NSError(domain: "SASUKEKeychain", code: 1)
                }
                guard let resolvedExpiry = session.expiry, resolvedExpiry > Date() else {
                    throw NSError(domain: "SASUKEKeyExpiry", code: 3, userInfo: [NSLocalizedDescriptionKey: "Máy chủ không trả về thời hạn key hợp lệ."])
                }
                keyExpiry = resolvedExpiry
                UserDefaults.standard.set(resolvedExpiry.timeIntervalSince1970, forKey: "sasuke.key.expiry")"""
    if key_source.count(old_activate) != 1:
        raise SystemExit("Expected exactly one activateKey token/expiry block; source mismatch.")
    key_source = key_source.replace(old_activate, new_activate, 1)
    
    old_restore = """            let token = try await requestNativeSession(key: savedKey, deviceID: deviceID)
                guard SASUKEKeychain.saveSessionToken(token) else {
                    throw NSError(domain: "SASUKEKeychain", code: 2)
                }
                keyExpiry = (UserDefaults.standard.object(forKey: "sasuke.key.expiry") as? Double)
                    .map { Date(timeIntervalSince1970: $0) }
                isAuthenticated = true"""
    new_restore = """            let session = try await requestNativeSession(key: savedKey, deviceID: deviceID)
                guard SASUKEKeychain.saveSessionToken(session.token) else {
                    throw NSError(domain: "SASUKEKeychain", code: 2)
                }
                guard let serverExpiry = session.expiry, serverExpiry > Date() else {
                    throw NSError(domain: "SASUKEKeyExpiry", code: 4, userInfo: [NSLocalizedDescriptionKey: "Không thể xác nhận thời hạn key từ máy chủ."])
                }
                keyExpiry = serverExpiry
                UserDefaults.standard.set(serverExpiry.timeIntervalSince1970, forKey: "sasuke.key.expiry")
                isAuthenticated = true"""
    if key_source.count(old_restore) != 1:
        raise SystemExit("Expected exactly one restoreSavedKey token/expiry block; source mismatch.")
    key_source = key_source.replace(old_restore, new_restore, 1)
    
    old_signature = "    private func requestNativeSession(key: String, deviceID: String) async throws -> String {"
    new_signature = """    private func serverExpiry(in value: Any, depth: Int = 0) -> Date? {
            guard depth <= 6 else { return nil }
            if let object = value as? [String: Any] {
                // IMPORTANT: the Worker returns both "expiresAt" (native session TTL,
                // capped at 30 days) and "keyExpiresAt" (the actual license expiry).
                // Always prefer the key/license expiry; never display the session expiry.
                let expiryKeys = [
                    "keyExpiresAt", "key_expires_at", "keyExpiry", "key_expiry",
                    "keyExpires", "key_expires", "keyExpire", "key_expire",
                    "expiresAt", "expires_at", "expiry", "expires", "expiration",
                    "expirationDate", "expiration_date", "validUntil", "valid_until",
                    "endDate", "end_date", "expireAt", "expire_at", "expiresOn",
                    "expires_on", "expiryDate", "expiry_date", "expireDate", "expire_date",
                    "expirationTime", "expiration_time", "validityEnd", "validity_end",
                    "expiredAt", "expired_at"
                ]
                for key in expiryKeys {
                    if let candidate = object[key], let date = serverExpiryValue(candidate) {
                        return date
                    }
                }
                for (key, candidate) in object {
                    let normalized = key.lowercased().replacingOccurrences(of: "_", with: "").replacingOccurrences(of: "-", with: "")
                    if normalized.contains("expiry") || normalized.contains("expire") || normalized.contains("validuntil") {
                        if let date = serverExpiryValue(candidate) { return date }
                    }
                }
                for key in ["data", "result", "key", "license", "record", "payload", "metadata"] {
                    if let nested = object[key], let date = serverExpiry(in: nested, depth: depth + 1) {
                        return date
                    }
                }
            } else if let array = value as? [Any] {
                for nested in array {
                    if let date = serverExpiry(in: nested, depth: depth + 1) { return date }
                }
            }
            return nil
        }
    
        private func serverExpiryValue(_ value: Any) -> Date? {
            if let number = value as? NSNumber {
                let timestamp = number.doubleValue
                guard timestamp > 100_000_000 else { return nil }
                return Date(timeIntervalSince1970: timestamp > 1_000_000_000_000 ? timestamp / 1000 : timestamp)
            }
            guard let raw = value as? String else { return nil }
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            if let timestamp = Double(text), timestamp > 100_000_000 {
                return Date(timeIntervalSince1970: timestamp > 1_000_000_000_000 ? timestamp / 1000 : timestamp)
            }
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = iso.date(from: text) { return date }
            iso.formatOptions = [.withInternetDateTime]
            if let date = iso.date(from: text) { return date }
            for format in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd"] {
                let formatter = DateFormatter()
                formatter.locale = Locale(identifier: "en_US_POSIX")
                formatter.timeZone = TimeZone(secondsFromGMT: 0)
                formatter.dateFormat = format
                if let date = formatter.date(from: text) { return date }
            }
            return nil
        }
    
        private func requestNativeSession(key: String, deviceID: String) async throws -> (token: String, expiry: Date?) {"""
    if key_source.count(old_signature) != 1:
        raise SystemExit("Expected one requestNativeSession declaration; source mismatch.")
    key_source = key_source.replace(old_signature, new_signature, 1)
    
    old_return = "        return token\n    }\n}\n\nprivate struct KeyWebsiteView"
    new_return = "        return (token: token, expiry: serverExpiry(in: json))\n    }\n}\n\nprivate struct KeyWebsiteView"
    if key_source.count(old_return) != 1:
        raise SystemExit("Expected one native session return point; source mismatch.")
    key_source = key_source.replace(old_return, new_return, 1)
    
    if "private func serverExpiry(in value: Any, depth: Int = 0)" not in key_source:
        raise SystemExit("KEY TIME parser insertion failed.")
    content_view.write_text(key_source)
    print("KEY TIME now refreshes from /api/native/verify on login and saved-key restoration; supports Unix seconds, milliseconds, and ISO dates.")
    
    
    
except SystemExit as key_patch_error:
    print(f"KEY TIME source-specific patch skipped safely: {key_patch_error}")


# Requested welcome/key-time/animation refinement (idempotent).
html = html_path.read_text()

# Replace the KEY TIME countdown card with a clear authenticated-success status.
# Authentication itself remains unchanged; this only changes the visible dashboard.
key_label = re.search(r'KEY\\s*(?:&nbsp;|\\s|·)*TIME', html, flags=re.I)
if key_label:
    div_tokens = list(re.finditer(r'</?div\\b[^>]*>', html[:key_label.start()], flags=re.I))
    div_stack = []
    for token in div_tokens:
        if token.group(0).startswith('</'):
            if div_stack:
                div_stack.pop()
        elif not token.group(0).endswith('/>'):
            div_stack.append(token.start())
    card_start = div_stack[-2] if len(div_stack) >= 2 else (div_stack[-1] if div_stack else -1)
    if card_start < 0:
        raise SystemExit("Could not locate the KEY TIME card wrapper.")
    depth = 0
    card_end = None
    for token in re.finditer(r'</?div\\b[^>]*>', html[card_start:], flags=re.I):
        tag = token.group(0)
        if tag.startswith('</'):
            depth -= 1
            if depth == 0:
                card_end = card_start + token.end()
                break
        elif not tag.endswith('/>'):
            depth += 1
    if card_end is None:
        raise SystemExit("Could not find the end of the KEY TIME card.")
    success_card = """<div class="sasuke-key-success" role="status" aria-label="Key Xác Thực Thành Công">
      <span class="sasuke-key-success-check" aria-hidden="true">✓</span>
      <span class="sasuke-key-success-text">Key Xác Thực Thành Công</span>
    </div>"""
    html = html[:card_start] + success_card + html[card_end:]
elif "sasuke-key-success" not in html:
    raise SystemExit("KEY TIME label was not found; refusing to leave the old countdown UI in place.")

if 'id="sasuke-key-success-animation"' not in html:
    key_success_css = r'''
<style id="sasuke-key-success-animation">
@keyframes sasukeKeySuccessEnter{0%{opacity:0;transform:translateY(9px) scale(.92);filter:blur(3px)}65%{opacity:1;transform:translateY(-2px) scale(1.035);filter:blur(0)}100%{opacity:1;transform:translateY(0) scale(1)}}
@keyframes sasukeKeyCheckPop{0%{opacity:0;transform:scale(.35) rotate(-35deg)}65%{opacity:1;transform:scale(1.22) rotate(8deg)}100%{opacity:1;transform:scale(1) rotate(0)}}
@keyframes sasukeKeyGreenGlow{0%,100%{box-shadow:0 0 12px #22c55e22, inset 0 0 12px #22c55e0a}50%{box-shadow:0 0 24px #22c55e55, inset 0 0 18px #22c55e18}}
@keyframes sasukeKeyTextGlow{0%,100%{text-shadow:0 0 7px #4ade8033}50%{text-shadow:0 0 13px #4ade80aa,0 0 22px #16a34a66}}
.sasuke-key-success{display:flex;align-items:center;justify-content:center;gap:10px;min-height:48px;padding:12px 16px;border:1px solid #22c55e66;border-radius:15px;background:linear-gradient(110deg,#052e1b99,#064e3b55,#052e1b99);animation:sasukeKeySuccessEnter .7s cubic-bezier(.2,.8,.2,1) both,sasukeKeyGreenGlow 3s ease-in-out .7s infinite}
.sasuke-key-success-check{display:inline-grid;place-items:center;width:25px;height:25px;flex:0 0 25px;border-radius:50%;color:#052e16;background:linear-gradient(145deg,#86efac,#22c55e);font-size:17px;font-weight:1000;box-shadow:0 0 14px #22c55e88;animation:sasukeKeyCheckPop .62s cubic-bezier(.2,.8,.2,1) both,sasukeKeyGreenGlow 2.4s ease-in-out .7s infinite}
.sasuke-key-success-text{color:#bbf7d0;font-weight:850;letter-spacing:.25px;animation:sasukeKeyTextGlow 2.8s ease-in-out .7s infinite}
@media(prefers-reduced-motion:reduce){.sasuke-key-success,.sasuke-key-success-check,.sasuke-key-success-text{animation:none!important}}
</style>
'''
    html = html.replace("</head>", key_success_css + "\\n</head>", 1)

if "id=\"sasuke-welcome-motion-refinement\"" not in html:
    import re
    # Remove the obsolete SOURCE 3105 / APPLY PATCH FFVN promo block as one section.
    patterns = [
        r'<section\b[^>]*>(?:(?!</section>).)*?SASUKE\s*[·•]\s*SOURCE\s*3105(?:(?!</section>).)*?</section>',
        r'<div\b[^>]*>(?:(?!</div>).)*?SASUKE\s*[·•]\s*SOURCE\s*3105(?:(?!</div>).)*?</div>',
    ]
    for pattern in patterns:
        html, count = re.subn(pattern, "", html, count=1, flags=re.I | re.S)
        if count:
            break

    # Replace the post-login success heading with a short welcome-back message.
    html = re.sub(
        r'Xác\s*Thực\s*Key\s*Thành\s*Công',
        'Chào mừng trở lại',
        html,
        count=1,
        flags=re.I
    )

    # Remove the redundant success caption under KEY TIME and the animated Sharingan
    # emblem in that status row; keep the KEY TIME value/countdown itself intact.
    html = re.sub(
        r'<(div|span|p|small|b)[^>]*>\s*(?:✓\s*)?Xác\s*Thực\s*Key\s*Thành\s*Công\s*</\1>',
        '',
        html,
        flags=re.I
    )
    html = re.sub(
        r"""<([a-z][a-z0-9]*)\b[^>]*(?:class|id)=["'][^"']*sharingan[^"']*["'][^>]*>.*?</\1>""",
        '',
        html,
        flags=re.I | re.S
    )

    motion_css = r'''
<style id="sasuke-welcome-motion-refinement">
/* A consistent, restrained motion language across the dashboard. */
@keyframes sasukePageEnter{from{opacity:0;transform:translateY(9px)}to{opacity:1;transform:translateY(0)}}
@keyframes sasukeSoftGlow{0%,100%{box-shadow:0 0 0 rgba(168,85,247,0)}50%{box-shadow:0 0 20px rgba(168,85,247,.18)}}
@keyframes sasukeWelcomeIn{from{opacity:0;transform:translateY(7px) scale(.985);filter:blur(3px)}to{opacity:1;transform:translateY(0) scale(1);filter:blur(0)}}
.page.show{animation:sasukePageEnter .42s cubic-bezier(.2,.7,.2,1) both}
.page.show > *{animation:sasukePageEnter .48s ease both}
.page.show .glass,.page.show .patch-card,.page.show .ffvn-files-entry,.page.show .ffvn-patch-manager,.page.show .sasuke-profile-head,.page.show .patch-head,.page.show .patch-packages-section,.page.show .row,.page.show .nv{animation:sasukePageEnter .48s ease both}
:is(.app-header,.topbar,.header,.brand-header,.app-brand-row){display:flex;align-items:center;justify-content:space-between;gap:12px;min-width:0}
:is(.brand,.app-brand,.brand-title,.app-title,.logo-title,.topbar-title,.header-title){min-width:0;max-width:100%;line-height:1.08;letter-spacing:.35px;font-weight:900;overflow-wrap:anywhere}
:is(.admin-name,.profile-name,.user-name,.admin-title,.admin-label,.profile-admin){max-width:100%;line-height:1.2;letter-spacing:.1px;font-weight:750;overflow-wrap:anywhere;word-break:break-word}
button,.nv,.patch-toggle,.ffvn-files-entry,.ffvn-patch-manager{transition:transform .2s ease,filter .2s ease,box-shadow .25s ease,border-color .2s ease}
button:active,.nv:active,.patch-toggle:active{transform:scale(.975)}
button:focus-visible,.nv:focus-visible{outline:2px solid #d8b4fe;outline-offset:3px}
.sasuke-welcome-message{animation:sasukeWelcomeIn .65s cubic-bezier(.2,.7,.2,1) both;text-shadow:0 0 18px #a855f755}
@media(prefers-reduced-motion:reduce){*,*::before,*::after{animation-duration:.01ms!important;animation-iteration-count:1!important;transition-duration:.01ms!important}}
</style>
'''
    if "</head>" in html:
        html = html.replace("</head>", motion_css + "\n</head>", 1)

    # If the original login-success banner exists, style it as the new welcome title.
    html = re.sub(
        r'(<(?:h1|h2|h3|p|b|strong)[^>]*>)\s*Chào mừng trở lại\s*(</(?:h1|h2|h3|p|b|strong)>)',
        r'<h2 class="sasuke-welcome-message">Chào mừng trở lại</h2>',
        html,
        count=1,
        flags=re.I
    )
    html_path.write_text(html)
    print("Removed obsolete SOURCE 3105 promo, replaced success message with welcome-back, removed redundant Sharingan status emblem, and added dashboard motion.")


# Full animated treatment for the Profile tab (idempotent).
html = html_path.read_text()
if 'id="sasuke-profile-full-motion"' not in html:
    profile_motion = r"""
<style id="sasuke-profile-full-motion">
@keyframes profileAura{0%,100%{opacity:.48;transform:scale(.96)}50%{opacity:1;transform:scale(1.035)}}
@keyframes profileRing{from{transform:rotate(0deg)}to{transform:rotate(360deg)}}
@keyframes profileShimmer{0%{background-position:180% 0}100%{background-position:-180% 0}}
@keyframes profileFloat{0%,100%{transform:translateY(0)}50%{transform:translateY(-3px)}}
@keyframes profileReveal{0%{opacity:0;transform:translateY(16px) scale(.975);filter:blur(5px)}100%{opacity:1;transform:translateY(0) scale(1);filter:blur(0)}}
@keyframes profilePulse{0%,100%{box-shadow:0 0 0 0 #a855f700,0 8px 26px #08030f55}50%{box-shadow:0 0 0 5px #a855f71b,0 8px 30px #a855f744}}
@keyframes profileSuccess{0%{transform:scale(.72);opacity:0}65%{transform:scale(1.14);opacity:1}100%{transform:scale(1)}}
.sasuke-profile-head,.sasuke-profile-list{position:relative;isolation:isolate;overflow:hidden}
.sasuke-profile-head{animation:profileReveal .72s cubic-bezier(.18,.78,.2,1) both,profilePulse 4.8s ease-in-out 1s infinite}
.sasuke-profile-head:before{content:"";position:absolute;inset:-55%;z-index:-1;pointer-events:none;background:conic-gradient(from 0deg,transparent 0 24%,#a855f72b 32%,#e9d5ff18 38%,transparent 48% 72%,#7c3aed24 82%,transparent 92%);animation:profileRing 18s linear infinite}
.sasuke-profile-head:after{content:"";position:absolute;inset:0;pointer-events:none;border-radius:inherit;background:linear-gradient(112deg,transparent 20%,#ffffff0a 42%,#d8b4fe25 50%,#ffffff08 57%,transparent 76%);background-size:220% 100%;animation:profileShimmer 7s ease-in-out infinite}
.sasuke-profile-head>div{position:relative;z-index:1;animation:profileFloat 5s ease-in-out 1s infinite}
.sasuke-profile-head h2{background:linear-gradient(90deg,#fff,#e9d5ff,#fff);background-size:180% auto;background-clip:text;-webkit-background-clip:text;color:transparent;animation:profileShimmer 5.5s linear infinite}
.profile-admin-name{display:inline-block;text-shadow:0 0 9px #c084fc88,0 0 22px #9333ea55}
.profile-logout{position:relative;z-index:2;overflow:hidden;box-shadow:0 0 16px #9333ea44;transition:transform .22s ease,filter .22s ease,box-shadow .25s ease}
.profile-logout:before{content:"";position:absolute;inset:0;pointer-events:none;background:linear-gradient(110deg,transparent 20%,#ffffff35 50%,transparent 80%);transform:translateX(-130%);transition:transform .55s ease}
.profile-logout:active{transform:scale(.94);filter:brightness(1.22);box-shadow:0 0 24px #c084fc88}
.profile-logout:active:before{transform:translateX(130%)}
.sasuke-profile-list{animation:profileReveal .78s cubic-bezier(.18,.78,.2,1) .12s both;border:1px solid #a855f755;box-shadow:0 10px 30px #08030f55,inset 0 0 24px #a855f711}
.sasuke-profile-list:before{content:"";position:absolute;inset:0;pointer-events:none;border-radius:inherit;background:radial-gradient(ellipse at 5% 0%,#a855f71c,transparent 48%),radial-gradient(ellipse at 100% 100%,#7c3aed16,transparent 45%)}
.sasuke-profile-list .row{position:relative;z-index:1;min-height:58px;padding:12px 14px;border-bottom:1px solid #c084fc18;animation:profileReveal .55s ease both;transition:background .25s ease,transform .25s ease}
.sasuke-profile-list .row:nth-child(1){animation-delay:.18s}
.sasuke-profile-list .row:nth-child(2){animation-delay:.28s}
.sasuke-profile-list .row:nth-child(3){animation-delay:.38s}
.sasuke-profile-list .row:last-child{border-bottom:0}
.sasuke-profile-list .row:active{background:#a855f71b;transform:translateX(2px)}
.sasuke-profile-list .row>span{color:#f5eaff;font-weight:700}
.sasuke-profile-list .row small{display:block;margin-top:4px;color:#c4b5d8;font-size:9px;line-height:1.4}
.sasuke-profile-list .row>b,.compat-status{display:inline-flex;align-items:center;justify-content:flex-end;gap:5px;text-shadow:0 0 12px #c084fc55}
.sasuke-profile-list .row>b:after,.compat-status:after{content:"";width:6px;height:6px;flex:0 0 6px;border-radius:50%;background:#c084fc;box-shadow:0 0 9px #c084fc;animation:profileAura 2s ease-in-out infinite}
.zalo-btn{width:36px;height:36px;display:grid;place-items:center;border:1px solid #c084fc66;border-radius:12px;background:linear-gradient(145deg,#6324a8,#25103e);box-shadow:0 0 14px #9333ea33;transition:transform .2s ease,box-shadow .25s ease}
.zalo-btn svg{width:19px;height:19px;fill:none;stroke:#f3e8ff;stroke-width:1.8;stroke-linecap:round;stroke-linejoin:round}
.zalo-btn:active{transform:scale(.88) rotate(-5deg);box-shadow:0 0 22px #c084fc88}
.page#pg-account.show .sasuke-profile-head:before{animation:profileRing 12s linear infinite,profileAura 3.5s ease-in-out infinite}
.page#pg-account:not(.show) .sasuke-profile-head:before,.page#pg-account:not(.show) .sasuke-profile-head:after{animation-play-state:paused}
@media(prefers-reduced-motion:reduce){.sasuke-profile-head,.sasuke-profile-head:before,.sasuke-profile-head:after,.sasuke-profile-head>div,.sasuke-profile-head h2,.sasuke-profile-list,.sasuke-profile-list .row,.profile-logout:before,.zalo-btn,.sasuke-profile-list .row>b:after,.compat-status:after{animation:none!important;transition:none!important;transform:none!important}}
</style>
"""
    if "</head>" not in html:
        raise SystemExit("Profile animation injection failed: </head> not found.")
    html = html.replace("</head>", profile_motion + "\n</head>", 1)
    html_path.write_text(html)
    print("Added full purple Sharingan-inspired animation to the SASUKE profile tab.")


# Final home-screen cleanup: retain the welcome panel and the three bundled packages only.
html = html_path.read_text()
home_start = html.find('<div class="page show" id="pg-home">')
packages_start = html.find('<section class="patch-packages-section">', home_start)
create_start = html.find('<section class="patch-create-panel">', home_start)
if home_start < 0 or packages_start < 0:
    raise SystemExit("Could not locate the home patch package section.")
if create_start >= 0 and create_start < packages_start:
    html = html[:create_start] + html[packages_start:]

# Remove any leftover standalone restore action, without touching the package cards.
html = re.sub(
    r'<button\b[^>]*class=["\'][^"\']*patch-restore-action[^"\']*["\'][\s\S]*?</button>',
    '',
    html,
    count=1,
    flags=re.I
)

# Animate the authenticated-success state on the welcome panel as well as its entrance.
if 'id="sasuke-welcome-success-motion"' not in html:
    success_motion = r'''
<style id="sasuke-welcome-success-motion">
@keyframes sasukeAuthGlow{0%,100%{opacity:.88;text-shadow:0 0 7px #c084fc55;transform:translateY(0)}50%{opacity:1;text-shadow:0 0 15px #d8b4fe,0 0 27px #9333ea99;transform:translateY(-1px)}}
@keyframes sasukeAuthCheck{0%{opacity:0;transform:scale(.55) rotate(-18deg)}65%{opacity:1;transform:scale(1.18) rotate(5deg)}100%{opacity:1;transform:scale(1) rotate(0)}}
.sasuke-welcome-panel{will-change:transform,opacity,box-shadow}
.sasuke-welcome-subtitle{display:flex;align-items:center;gap:7px;animation:sasukeAuthGlow 2.8s ease-in-out infinite}
.sasuke-welcome-subtitle:before{content:"✓";display:inline-grid;place-items:center;width:17px;height:17px;flex:0 0 17px;border-radius:50%;color:#f5eaff;background:linear-gradient(145deg,#8b5cf6,#6d28d9);box-shadow:0 0 10px #a855f7aa;animation:sasukeAuthCheck .65s cubic-bezier(.2,.8,.2,1) both,sasukeAuthGlow 2.8s ease-in-out .65s infinite}
@media(prefers-reduced-motion:reduce){.sasuke-welcome-subtitle,.sasuke-welcome-subtitle:before{animation:none!important}}
</style>
'''
    html = html.replace("</head>", success_motion + "\n</head>", 1)

html_path.write_text(html)
print("Removed the home patch create/import/restore panel; retained welcome panel and bundled patch cards with animated authentication success.")

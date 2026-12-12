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

from pathlib import Path
import sys

root = Path(sys.argv[1])
html_path = root / "sasuke_dashboard.html"
swift_path = root / "SasukeDashboardView.swift"
html = html_path.read_text()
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

html = html[:start] + html[end:]
ffvn = '<div class="page" id="pg-ffvn">'
ffvn_end = html.index(
    '      <button class="patch-import-action" type="button" data-native-action="openFreeFire"',
    html.index(ffvn)
)
heading = '''      <div class="patch-head"><p class="patch-kicker">SASUKE · FFVN</p><h2 class="ptitle">QUẢN LÝ PATCH</h2><p class="patch-subtitle">Áp dụng và khôi phục patch bằng bộ xử lý gốc của source 3105.</p></div>
'''
html = html[:ffvn_end] + heading + patch_ui + '\n' + html[ffvn_end:]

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


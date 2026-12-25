extends Node
signal startup_check_finished(update_available: bool)
## Patchable updater UI and installation logic. Instantiated only after the
## startup bootstrap has mounted the selected resource pack.

const CHANNEL := "storage-preview"
const MANIFEST_URL := "https://github.com/AkitaAttribute/StorageGame/releases/download/preview/manifest.json"
const UPDATE_DIR := "user://updates"
const INSTALLED_METADATA := "user://updates/installed.json"
const PENDING_PACK := "user://updates/download.pck.part"
const PENDING_METADATA := "user://updates/installed.json.part"
const SUCCESS_DELAY := 3.0
const MAX_DOWNLOAD_RETRIES := 3
const MAX_MANIFEST_RETRIES := 3
const STARTUP_UPDATE_TIMEOUT := 12.0
const PCK_MAGIC := 0x43504447

var _manifest_http: HTTPRequest
var _download_http: HTTPRequest
var _download_dialog: ConfirmationDialog
var _notice_dialog: AcceptDialog

var _available_build := 0
var _current_build := 0
var _pending_url := ""
var _pending_sha256 := ""
var _pending_size := 0
var _installing := false
var _download_retries := 0
var _manifest_retries := 0
var _manual_check := false
var _manifest_check_active := false
var _last_manifest_build := 0
var _startup_result_sent := false

func _report_startup_check(update_available: bool) -> void:
    if _startup_result_sent:
        return
    _startup_result_sent = true
    startup_check_finished.emit(update_available)

# The caller obtains the effective build from the already-mounted bootstrap.
func configure(build: int) -> void:
    _current_build = build

func _ready() -> void:
    if Engine.is_editor_hint() or DisplayServer.get_name() == "headless":
        call_deferred("_report_startup_check", false)
        return
    if OS.get_name() != "Windows" and OS.get_name() != "Android":
        call_deferred("_report_startup_check", false)
        return

    _manifest_http = HTTPRequest.new()
    _manifest_http.use_threads = true
    _manifest_http.timeout = 20.0
    add_child(_manifest_http)
    _manifest_http.request_completed.connect(_on_manifest_received)

    _download_http = HTTPRequest.new()
    _download_http.use_threads = true
    _download_http.download_file = PENDING_PACK
    _download_http.timeout = 300.0
    add_child(_download_http)
    _download_http.request_completed.connect(_on_pack_received)

    _download_dialog = ConfirmationDialog.new()
    _download_dialog.title = "Storage Game Update"
    _download_dialog.ok_button_text = "Download"
    _download_dialog.cancel_button_text = "Later"
    _download_dialog.confirmed.connect(_begin_download)
    add_child(_download_dialog)

    _notice_dialog = AcceptDialog.new()
    _notice_dialog.title = "Storage Game Update"
    add_child(_notice_dialog)

    call_deferred("_check_for_update")
    get_tree().create_timer(STARTUP_UPDATE_TIMEOUT).timeout.connect(_finish_startup_after_timeout)

func _finish_startup_after_timeout() -> void:
    if _startup_result_sent:
        return
    if _manifest_http != null and _manifest_check_active:
        _manifest_http.cancel_request()
        _manifest_check_active = false
        _manifest_retries = MAX_MANIFEST_RETRIES
    print("STARTUP_UPDATE_TIMEOUT_FALLBACK")
    _report_startup_check(false)

func _read_installed_metadata() -> Dictionary:
    if not FileAccess.file_exists(INSTALLED_METADATA):
        return {}
    var file := FileAccess.open(INSTALLED_METADATA, FileAccess.READ)
    if file == null:
        return {}
    var parsed: Variant = JSON.parse_string(file.get_as_text())
    if typeof(parsed) != TYPE_DICTIONARY:
        return {}
    return parsed as Dictionary

func check_now() -> void:
    if _manifest_http == null or _installing or _manifest_check_active:
        return
    _manual_check = true
    _manifest_retries = 0
    _check_for_update()

func _check_for_update() -> void:
    if _manifest_http == null or (_startup_result_sent and not _manual_check):
        return
    _manifest_check_active = true
    var err := _manifest_http.request(MANIFEST_URL + "?check=" + str(Time.get_ticks_msec()) + "-" + str(Time.get_unix_time_from_system()), ["Cache-Control: no-cache", "Pragma: no-cache"])
    if err != OK:
        _manifest_check_active = false
        _manual_check = false
        _show_notice("Update check could not start: " + error_string(err))

func _on_manifest_received(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
    if _startup_result_sent and not _manual_check:
        return
    if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
        if _manifest_retries < MAX_MANIFEST_RETRIES and (response_code == 404 or response_code >= 500 or response_code == 429 or result != HTTPRequest.RESULT_SUCCESS):
            _manifest_retries += 1
            await get_tree().create_timer(2.0 * _manifest_retries).timeout
            _check_for_update()
            return
        _manifest_check_active = false
        _manual_check = false
        _show_notice("Update check failed (%d / HTTP %d). Installed build: %d." % [result, response_code, _current_build])
        return
    _manifest_check_active = false
    _manifest_retries = 0
    var manual := _manual_check
    _manual_check = false
    var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
    if typeof(parsed) != TYPE_DICTIONARY:
        _show_notice("Update server returned invalid JSON.")
        return
    var manifest: Dictionary = parsed as Dictionary
    if str(manifest.get("channel", "")) != CHANNEL:
        _show_notice("Update server returned an unexpected channel.")
        return
    var build := int(manifest.get("build", 0))
    _last_manifest_build = build
    print("Storage Game updater: installed=", _current_build, " published=", build)
    if build <= 0:
        _show_notice("Update server returned an invalid build number.")
        return
    if build <= _current_build:
        _report_startup_check(false)
        if manual:
            _show_notice("Installed build: %d.\nPublished build: %d.\nNo newer update found." % [_current_build, build])
        return

    var platform_key := "windows" if OS.get_name() == "Windows" else "android"
    var platform_data: Variant = manifest.get(platform_key, {})
    if typeof(platform_data) != TYPE_DICTIONARY:
        _show_notice("Update manifest has no valid " + platform_key + " entry.")
        return
    var info: Dictionary = platform_data as Dictionary
    var url := str(info.get("url", ""))
    var sha := str(info.get("sha256", "")).to_lower()
    var size := int(info.get("bytes", 0))
    if not url.begins_with("https://github.com/AkitaAttribute/StorageGame/releases/download/preview/"):
        _show_notice("Update build %d contains an invalid download URL." % build)
        return
    if not valid_sha256(sha) or size <= 0:
        _show_notice("Update build %d contains an invalid checksum or file size." % build)
        return

    _available_build = build
    _pending_url = url
    _pending_sha256 = sha
    _pending_size = size
    _report_startup_check(true)
    _download_dialog.dialog_text = "preview build %d is available.\nInstalled build: %d.\n\nDownload and install this update?\nThe game will close or restart automatically after success." % [build, _current_build]
    _download_dialog.popup_centered(Vector2i(570, 270))

# SHA-256 is a 64-digit string, not an integer; validate each digit.
static func valid_sha256(value: String) -> bool:
    if value.length() != 64:
        return false
    for i in range(value.length()):
        if not "0123456789abcdefABCDEF".contains(value.substr(i, 1)):
            return false
    return true

func _begin_download() -> void:
    _download_retries = 0
    _request_download()

func _request_download() -> void:
    if _installing:
        return
    if _pending_url.is_empty() or _available_build <= _current_build:
        _show_notice("No newer update is available to download.")
        return
    var directory_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(UPDATE_DIR))
    if directory_error != OK:
        _show_notice("Unable to create the update folder.")
        return
    if FileAccess.file_exists(PENDING_PACK):
        var remove_error := DirAccess.remove_absolute(ProjectSettings.globalize_path(PENDING_PACK))
        if remove_error != OK:
            _show_notice("Unable to remove the previous partial download: " + error_string(remove_error))
            return
    _download_http.download_file = PENDING_PACK
    var err := _download_http.request(_pending_url + ("&" if _pending_url.contains("?") else "?") + "attempt=" + str(Time.get_unix_time_from_system()), ["Cache-Control: no-cache", "Pragma: no-cache"])
    if err != OK:
        _show_notice("Could not begin the download (%d)." % err)
        return
    _notice_dialog.dialog_text = "Downloading preview build %d...\nKeep Storage Game open until the download completes." % _available_build
    _notice_dialog.popup_centered(Vector2i(510, 180))
    print("Storage Game: downloading preview build ", _available_build)

func _on_pack_received(result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
    _notice_dialog.hide()
    if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
        if _download_retries < MAX_DOWNLOAD_RETRIES and (response_code == 404 or response_code >= 500 or response_code == 429 or result != HTTPRequest.RESULT_SUCCESS):
            _download_retries += 1
            _notice_dialog.dialog_text = "Download temporarily unavailable (HTTP %d). Retrying %d/%d..." % [response_code, _download_retries, MAX_DOWNLOAD_RETRIES]
            _notice_dialog.popup_centered(Vector2i(530, 200))
            await get_tree().create_timer(2.0 * _download_retries).timeout
            _request_download()
            return
        _show_notice("Update download failed (%d / HTTP %d).\n\nStorage Game will remain open. Reopen the game to check for a newer update." % [result, response_code])
        return
    # The initial Download click authorizes the complete update transaction.
    # Installation revalidates the downloaded pack before committing anything.
    _notice_dialog.title = "Storage Game Update"
    _notice_dialog.dialog_text = "Verifying and installing build %d..." % _available_build
    _notice_dialog.popup_centered(Vector2i(530, 200))
    _notice_dialog.get_ok_button().hide()
    # Render the installation status before doing file I/O.
    await get_tree().process_frame
    await _install_downloaded_pack()

# Revalidate at install time too, rather than trusting an earlier download.
func _verify_pending_pack() -> String:
    if _available_build <= _current_build or _pending_size <= 0 or _pending_sha256.length() != 64:
        return "The update metadata is invalid or the build is not newer."
    if not FileAccess.file_exists(PENDING_PACK):
        return "The downloaded update was not found."
    var file := FileAccess.open(PENDING_PACK, FileAccess.READ)
    if file == null:
        return "Unable to read the downloaded update: " + error_string(FileAccess.get_open_error())
    if file.get_length() != _pending_size or file.get_length() < 4:
        file.close()
        return "The downloaded update has an unexpected size."
    var magic := file.get_32()
    file.close()
    if magic != PCK_MAGIC:
        return "The downloaded update is not a valid Godot resource pack."
    if FileAccess.get_sha256(PENDING_PACK).to_lower() != _pending_sha256:
        return "The downloaded update failed SHA-256 verification."
    return ""

# The activation metadata is committed last, by same-directory atomic rename.
# Never overwrite the currently active resource pack or truncate its metadata.
# Returns an error message without quitting, even if the new pack is orphaned.
func _commit_downloaded_pack() -> String:
    var verification_error := _verify_pending_pack()
    if not verification_error.is_empty():
        return verification_error
    var installed_path := "%s/storage-preview-build-%d-%s.pck" % [UPDATE_DIR, _available_build, Crypto.new().generate_random_bytes(8).hex_encode()]
    if FileAccess.file_exists(installed_path):
        return "Unable to allocate a unique update filename. Please retry."
    var absolute_target := ProjectSettings.globalize_path(installed_path)
    var err := DirAccess.rename_absolute(ProjectSettings.globalize_path(PENDING_PACK), absolute_target)
    if err != OK:
        return "Unable to install the downloaded update: " + error_string(err)
    # The verified pack must still be intact at its final destination.
    if FileAccess.get_sha256(installed_path).to_lower() != _pending_sha256:
        return "The installed resource pack failed SHA-256 verification."
    var metadata := {"channel": CHANNEL, "build": _available_build, "path": installed_path}
    var config := FileAccess.open(PENDING_METADATA, FileAccess.WRITE)
    if config == null:
        return "Unable to write update activation metadata: " + error_string(FileAccess.get_open_error())
    config.store_string(JSON.stringify(metadata))
    config.flush()
    var write_error := config.get_error()
    config.close()
    if write_error != OK:
        return "Unable to save update activation metadata: " + error_string(write_error)
    var check := FileAccess.open(PENDING_METADATA, FileAccess.READ)
    if check == null:
        return "Unable to verify update activation metadata."
    var parsed: Variant = JSON.parse_string(check.get_as_text())
    check.close()
    if not parsed is Dictionary or str(parsed.get("channel", "")) != CHANNEL or int(parsed.get("build", 0)) != _available_build or str(parsed.get("path", "")) != installed_path:
        return "Update activation metadata failed verification."
    err = DirAccess.rename_absolute(ProjectSettings.globalize_path(PENDING_METADATA), ProjectSettings.globalize_path(INSTALLED_METADATA))
    if err != OK:
        return "Unable to activate the update: " + error_string(err)
    return ""

func _install_downloaded_pack() -> void:
    if _installing:
        return
    _installing = true
    var verification_error := _verify_pending_pack()
    if not verification_error.is_empty():
        _installing = false
        _show_notice(verification_error)
        return
    # Persist an active game before committing the update. Do not quit if
    # saving fails. A menu-only session has no active game to save.
    var scene := get_tree().current_scene
    if scene != null and scene.has_method("save_game"):
        var saved: Variant = scene.call("save_game")
        if saved is bool and not saved:
            _installing = false
            _show_notice("Unable to save your current game. The update was not activated.")
            return
    var install_error := _commit_downloaded_pack()
    if not install_error.is_empty():
        _installing = false
        _show_notice(install_error + "\n\nStorage Game will remain open. Your previous update is retained.")
        return
    _current_build = _available_build
    await _finish_successful_install()

func _finish_successful_install() -> void:
    # Godot's restart-on-exit API is desktop-only. A normal Android quit
    # is the supported fallback; do not launch a second activity/process.
    var restart := OS.get_name() == "Windows"
    process_mode = Node.PROCESS_MODE_ALWAYS
    get_tree().paused = true
    _notice_dialog.title = "Update installed successfully"
    var action := "Restarting" if restart else "Closing"
    var reopen_hint := "" if restart else "\nReopen the app to play the new build."
    # Show a live countdown, not just a static three-second notice.
    for seconds in range(int(SUCCESS_DELAY), 0, -1):
        var unit := "second" if seconds == 1 else "seconds"
        _notice_dialog.dialog_text = "Build %d installed successfully.\n\n%s Storage Game automatically in %d %s.%s" % [_available_build, action, seconds, unit, reopen_hint]
        if not _notice_dialog.visible:
            _notice_dialog.popup_centered(Vector2i(600, 250))
        _notice_dialog.get_ok_button().hide()
        await get_tree().create_timer(1.0, true, false, true).timeout
    if restart:
        OS.set_restart_on_exit(true)
    get_tree().quit(0)

func _show_notice(message: String) -> void:
    _report_startup_check(false)
    push_warning("Storage Game updater: " + message)
    _notice_dialog.title = "Storage Game Update"
    _notice_dialog.get_ok_button().show()
    _notice_dialog.dialog_text = message
    _notice_dialog.popup_centered(Vector2i(530, 200))

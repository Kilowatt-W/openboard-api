# OpenBoard Web Sync · 0.1.0 preview

[Source and server](https://github.com/Kilowatt-W/openboard-api) · [Test builds](https://github.com/Kilowatt-W/openboard-api/releases)

Independent connector for the original OpenBoard 0.3.0 desktop apps. Requires the matching OpenBoard Web server in this repository. No third-party sync service. This is a whole-workspace replica, not a remote login or project filter. Try disposable workspaces first. Do not mix independent sync connectors on the same board.

## Setup

1. Back up the entire server volume and all desktop stores, including the attachments folders. Use separate stores with unique device IDs. Do not copy the same SQLite file to both ends. Start with one populated workspace and otherwise empty stores.
2. Run the server as described in the repository README. In your web account open **Persönliche API-Tokens · Web Sync**. Create a separate token per device, with read access or sync access. Copy it once. Never enter a password in the connector.
3. Download the ZIP for your operating system and CPU. darwin means macOS, amd64 means x86-64, arm64 means Apple Silicon or other ARM64. Verify the SHA256SUMS file. Unzip the complete folder. Preview binaries have no publisher signature or Apple notarization. Build from the reviewed source if required by local policy. On Unix ensure bin/web-sync is executable before adding it.
4. In OpenBoard use Settings → Connectors → Add, selecting the web-sync folder containing connector.json. On Linux, or from the original CLI, use `openboard connector add /path/to/web-sync --yes`. Use the original executable for your platform. Re-add the folder to update.
5. Set the server URL including scheme (no /api suffix) and personal token in the connector settings. For another computer use a trusted HTTPS endpoint. Plain HTTP is limited to loopback. Keep the token secret, use the built-in secret field and avoid shell history. Use Validate, then enable and Run Now. The app runs scheduled sync every minute while open, or use `openboard connector serve`.
6. The default **download** receives all projects into the local database. Local edits in this mode are not uploaded or automatically erased. **both** sends local changes including existing data and deletions. The first run merges by internal IDs, not matching names. Never enable both on a store containing unrelated projects. Changing account, role, direction, server or device requires review and connector reset. A new token with the same account and rights can be used without resetting.

## Rights and conflicts

Read tokens never upload. Editors can send work items, item order, links, pins, time and files for existing projects. Create shared projects and lanes on the server first. Only admins can sync project definitions, modules, labels and lanes. Role-excluded changes are counted and skipped. A token cannot administer web accounts. Disable a device by revoking its token. Previously downloaded files and data remain on that device.

Changes use the native OpenBoard clock per field. Different fields merge. Older edits remain in History where supported. Duplicate change IDs are ignored. The connector reports older edits, renumbering, role exclusions and file size exclusions. On a refusal, processing stops with an error and the corresponding cursor stays in place. Inspect History, fix the data or permissions, then retry. Accepted changes in a partial batch are not rolled back. Back up before any reset. Correct device clocks are important.

## Files

Include attachments is on by default. Files from 1 byte to 10 MiB use task ID, filename and SHA-256. Identical copies under the same name coalesce. Different contents are retained separately. The file inventory is checked every run. Empty and oversized files are skipped. A missing file may require restoring it from backup. By default an attachment removed on only one side may be copied back. Optional removal propagation acts on a previously matched copy and can permanently delete it. Enable consistently on all devices only after testing. No automatic backup or malware scanning of files.

## Build and tests

Go 1.22 or later, standard library only. From connector/ use `go build -o bin/web-sync .` (Windows: bin/web-sync.exe) for your platform or `go run ./cmd/package` for six ZIPs in ../dist. From the repository root set TEST_OPENBOARD to the absolute path of the original CLI and run `node sync.test.mjs` with Node 24. TEST_CONNECTOR may point to an unpacked build. The test uses disposable databases and an HTTP test adapter for the file routes. It never uses your normal board. Windows x64 was exercised locally with the original 0.3.0 CLI. Other builds require native validation. The connector contract is documented [upstream](https://github.com/igorsyrbu/openboard/blob/main/CONNECTORS.md).

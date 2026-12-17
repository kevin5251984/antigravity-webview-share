# antigravity-webview-share

A small macOS command-line tool that lets several Google accounts in
[Antigravity](https://antigravity.google/) share the **same built-in browser
(webview) logins**, so switching accounts no longer logs you out of sites such
as Mercari inside Antigravity's browser.

## Why

Antigravity keeps a separate Electron storage partition for each signed-in
Google account:

```
~/Library/Application Support/antigravity/Partitions/hub-browser-<hash>
```

`<hash>` is an 8-hex-digit FNV-1a variant of `email.trim().toLowerCase()`.
Before an account is known, Antigravity uses `hub-browser-anonymous`.
Because each Google account gets its own folder, cookies and site logins in the
built-in browser are kept separately per account. When you switch the Google
account (for example with an account switcher), the browser shows the other
account's storage, and sites appear logged out.

This tool replaces a secondary account's partition folder with a symlink to the
primary account's folder. Both accounts then read and write the same webview
storage. This was verified on Antigravity 2.41.1: the symlink survived an app
relaunch and an account switch, and the site login stayed in place.

## Install

Download the script:

```bash
curl -fsSL -o antigravity-webview-share \
  https://raw.githubusercontent.com/kevin5251984/antigravity-webview-share/main/antigravity-webview-share
chmod +x antigravity-webview-share
```

Or clone the repository:

```bash
git clone https://github.com/kevin5251984/antigravity-webview-share.git
cd antigravity-webview-share
```

The script is plain bash and uses only tools that ship with macOS. No
dependencies are required.

## Usage

```bash
# Which folder does an email map to?
./antigravity-webview-share hash alice@example.com
# -> hub-browser-94a4b546

# Show existing hub-browser-* folders (size, symlink or not, target)
# and which folder each email maps to.
./antigravity-webview-share list alice@example.com bob@example.com

# Preview first: nothing is changed with --dry-run.
./antigravity-webview-share link --primary alice@example.com bob@example.com --dry-run

# Make bob@example.com use alice@example.com's webview storage.
# Antigravity is quit first (you are asked to confirm unless --yes),
# data is backed up, and --relaunch opens Antigravity again afterwards.
./antigravity-webview-share link --primary alice@example.com bob@example.com --relaunch

# Several secondary accounts at once:
./antigravity-webview-share link --primary alice@example.com bob@example.com carol@example.org

# Undo: remove the symlink and restore the secondary's original folder
# from the backup directory printed by `link`.
./antigravity-webview-share unlink bob@example.com \
  --backup ~/antigravity-webview-backup-YYYYMMDD-HHMMSS --relaunch
```

### What `link` does

1. Checks that the primary folder exists and is a real directory (not a symlink).
2. Skips secondary accounts that are already linked to the primary.
3. Quits Antigravity if it is running (asks `y/N` unless `--yes`).
4. Creates `~/antigravity-webview-backup-YYYYMMDD-HHMMSS/` and copies the
   primary folder (`<folder>-backup`) and each existing secondary folder
   (`<folder>-copy`) into it.
5. Moves each existing secondary folder to `<backup>/<folder>-original`.
6. Creates a relative symlink `<secondary folder> -> <primary folder>`.
7. Reopens Antigravity if `--relaunch` was given and the tool quit it.

`<folder>` is the partition folder name, for example `hub-browser-94a4b546`.
Nothing is ever deleted: data is only copied or moved into the backup folder.
The tool only touches the `Partitions` folder and the backup folder, and never
reads or prints cookie contents.

### What `unlink` does

Moves the symlink into the backup folder (as `<folder>-symlink`) and moves
`<backup>/<folder>-original` back into place. If the secondary account had no
folder before linking, there is nothing to restore and Antigravity creates a
fresh empty folder the next time that account opens the browser.

### Options and environment

| Option / variable | Meaning |
| --- | --- |
| `--dry-run` | Show what would be done without changing anything (`link`, `unlink`). |
| `--yes`, `-y` | Do not ask before quitting Antigravity. |
| `--relaunch` | Reopen Antigravity afterwards if the tool quit it. |
| `--backup <dir>` | `link`: custom backup directory. `unlink`: required, the backup to restore from. |
| `ANTIGRAVITY_PARTITIONS_DIR` | Override the `Partitions` folder. |
| `ANTIGRAVITY_ACCOUNTS_FILE` | Override `~/.gemini/google_accounts.json`, used by `list` when no emails are given (best effort). |
| `ANTIGRAVITY_SKIP_APP_CONTROL=1` | Never quit or relaunch Antigravity. App control is also skipped automatically outside macOS. |

### Adding another account later

A newly added Google account gets its own new partition folder. Run `link`
again with that account as a secondary.

## Caveats

- **Unofficial.** This project is not affiliated with or endorsed by Google.
  It relies on undocumented folder naming inside Antigravity and may stop
  working after an Antigravity update.
- **Shared logins.** After linking, the accounts share the same webview
  logins and site data. Logging out of a site in one account logs it out in
  the other accounts too.
- Sharing site logins across your Google accounts is your own choice; make
  sure every linked account is one you control and trust.
- Quit Antigravity before changing the folders. The tool does this for you,
  but do not use the browser while it runs.
- Keep the backup folder until you are sure everything works.

## Tests

```bash
bash tests/run.sh
```

The tests use a temporary fake `HOME` and never touch real Antigravity data.
If `node` is installed, the hash is also cross-checked against a JavaScript
reference implementation.

## 繁體中文說明

Antigravity 會依目前登入的 Google 帳號，分別建立內建瀏覽器（webview）的儲存資料夾
`hub-browser-<hash>`，所以切換帳號後，瀏覽器裡的網站（例如 Mercari）會變成登出狀態。

這個工具會把次要帳號的資料夾改成指向主要帳號資料夾的 symlink，讓多個帳號共用同一份
webview 登入資料。

```bash
./antigravity-webview-share list alice@example.com bob@example.com
./antigravity-webview-share link --primary alice@example.com bob@example.com --dry-run
./antigravity-webview-share link --primary alice@example.com bob@example.com --relaunch
./antigravity-webview-share unlink bob@example.com --backup ~/antigravity-webview-backup-YYYYMMDD-HHMMSS
```

- 執行前會先備份，原本的次要帳號資料夾只會搬到備份資料夾，不會刪除任何資料。
- 共用之後，在其中一個帳號登出網站，其他帳號也會一起登出。
- 這是非官方工具，Antigravity 更新後可能失效。
- 是否讓多個 Google 帳號共用網站登入，請自行判斷。

## License

[MIT](LICENSE)

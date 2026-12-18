# GitHub Copilot CLI

GitHub Copilot CLI（`copilot` コマンド）を npm (`@github/copilot`) でインストールするスクリプトです。
Copilot CLI は Node.js 22 以上が必要なため、見つからないときは Node.js も入れます。

## ファイル
| ファイル | 対象 OS |
|---|---|
| `install.sh` | Linux・macOS・WSL |
| `install.ps1` | Windows |

## インストール
```bash
./install.sh            # Linux / macOS / WSL
./install.sh --help     # オプションの一覧
```
```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1          # Windows
powershell -ExecutionPolicy Bypass -File .\install.ps1 -Help    # オプションの一覧
```
終わったら新しいターミナルで `copilot` を起動し、`/login` で GitHub にサインインしてください（Copilot のサブスクリプションが必要です）。

## 動作
- `copilot` が見つかれば何もしません（npm・Homebrew・WinGet などで入れたものも含みます）。
- Node.js 22 以上が無いときだけ、公式サイトから最新の LTS をダウンロードし、SHA256 を照合してから入れます（sudo・管理者権限は不要）。配置は [claude/README.md](../claude/README.md) の Node.js と同じで、共用します。
  - Linux・macOS・WSL: `~/.local/opt/node-<版>-<OS>` に展開し、`node` / `npm` / `npx` / `corepack` のリンクを `~/.local/bin` に置きます。64bit（x86_64 / arm64）のみ対応です。
  - Windows: `~\.local\opt\node-<版>-<OS>` に展開し、ジャンクション `~\.local\opt\node` をユーザーの PATH に追加します。22 未満の `node` が既にある場合はエラーで止まるので、更新してから再実行してください。
- Copilot CLI は npm でユーザー領域に入れます（sudo・管理者権限は不要）。
  - Linux・macOS・WSL: `npm install -g --prefix ~/.local @github/copilot`（`~/.local/bin/copilot`）。`~/.local/bin` が無ければ `~/.bashrc` / `~/.zshrc` の PATH に追加します。
  - Windows: `npm install -g --prefix ~\.local\opt\npm-global @github/copilot`。このフォルダをユーザーの PATH に追加します。
- `~/.npmrc` に `ignore-scripts=true` があっても、このインストールに限りスクリプトを有効にして実行します（公式の案内どおり）。
- WSL では、Windows 側の PATH（`/mnt/c/...`）にある `node` / `npm` / `copilot` は無視し、Linux 版を入れます。
- Linux では OpenSSL 3（または 1.1.1）のランタイムライブラリが必要です。macOS は 14 以上が対象です。

## 更新
自動では更新しません。`copilot update` で更新できます。npm で直接更新する場合:
```bash
npm install -g --prefix ~/.local @github/copilot@latest                      # Linux / macOS / WSL
```
```powershell
npm install -g --prefix "$HOME\.local\opt\npm-global" '@github/copilot@latest'   # Windows
```

import Foundation

public enum ShellIntegrationService {
    private static var appSupportDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return appSupport.appendingPathComponent("tCosmos", isDirectory: true)
    }

    private static var baseIntegrationDirectory: URL {
        appSupportDirectory.appendingPathComponent("shell-integration", isDirectory: true)
    }

    public static var historyDirectory: URL {
        appSupportDirectory.appendingPathComponent("history", isDirectory: true)
    }

    public static func sanitizedPaneToken(_ paneId: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = paneId.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let token = String(cleaned)
        return token.isEmpty ? "default" : token
    }

    public static func historyFileURL(forPaneId paneId: String, shell: ShellKind) -> URL {
        let token = sanitizedPaneToken(paneId)
        switch shell {
        case .zsh:
            return historyDirectory.appendingPathComponent("\(token).zsh_history")
        case .bash:
            return historyDirectory.appendingPathComponent("\(token).bash_history")
        case .fish:
            let dataHome = ProcessInfo.processInfo.environment["XDG_DATA_HOME"]
                .flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/share", isDirectory: true)
            let fishToken = token.replacingOccurrences(of: "-", with: "_")
            return dataHome
                .appendingPathComponent("fish", isDirectory: true)
                .appendingPathComponent("tcosmos_\(fishToken)_history")
        case .pwsh, .sh, .custom:
            return historyDirectory.appendingPathComponent("\(token).history")
        }
    }

    public static func applyIsolatedHistory(
        paneId: String,
        shell: ShellKind,
        environment: inout [String: String]
    ) {
        let token = sanitizedPaneToken(paneId)
        switch shell {
        case .fish:
            let fishToken = token.replacingOccurrences(of: "-", with: "_")
            let sessionName = "tcosmos_\(fishToken)"
            environment["TCOSMOS_FISH_HISTORY"] = sessionName
            environment["fish_history"] = sessionName
            environment.removeValue(forKey: "TCOSMOS_HISTFILE")
        case .zsh, .bash, .sh, .custom, .pwsh:
            try? FileManager.default.createDirectory(at: historyDirectory, withIntermediateDirectories: true)
            let fileURL = historyFileURL(forPaneId: paneId, shell: shell)
            environment["TCOSMOS_HISTFILE"] = fileURL.path
            environment["HISTFILE"] = fileURL.path
            environment.removeValue(forKey: "TCOSMOS_FISH_HISTORY")
        }
    }

    public static func removeHistoryFiles(forPaneId paneId: String) {
        let token = sanitizedPaneToken(paneId)
        for shell in [ShellKind.zsh, .bash, .fish, .sh] {
            let url = historyFileURL(forPaneId: token, shell: shell)
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Configures non-intrusive shell integration in Application Support without touching ~/.zshrc or ~/.bashrc.
    public static func applyNonIntrusiveIntegration(
        shell: ShellKind,
        arguments: inout [String],
        environment: inout [String: String]
    ) {
        environment["TCOSMOS_SHELL_INTEGRATION"] = "1"

        switch shell {
        case .zsh:
            guard !arguments.contains("--no-rcs"), !arguments.contains("-f") else { return }
            if let zshDir = ensureZshIntegrationFiles() {
                if let existingZdotdir = environment["ZDOTDIR"], !existingZdotdir.isEmpty {
                    environment["TCOSMOS_USER_ZDOTDIR"] = existingZdotdir
                } else {
                    environment.removeValue(forKey: "TCOSMOS_USER_ZDOTDIR")
                }
                environment["ZDOTDIR"] = zshDir.path
            }

        case .bash:
            guard !arguments.contains("--norc"), !arguments.contains("--noprofile") else { return }
            if let bashInit = ensureBashIntegrationFile() {
                let isLogin = arguments.contains("-l") || arguments.contains("--login")
                if isLogin {
                    environment["TCOSMOS_BASH_LOGIN"] = "1"
                } else {
                    environment.removeValue(forKey: "TCOSMOS_BASH_LOGIN")
                }
                // Replace `-l` with `--init-file <script> -i` so bash runs our init script while preserving login sourcing.
                if arguments == ["-l"] || arguments == ["--login"] || arguments.isEmpty {
                    arguments = ["--init-file", bashInit.path, "-i"]
                } else {
                    var updated = arguments.filter { $0 != "-l" && $0 != "--login" }
                    if !updated.contains("--init-file") && !updated.contains("--rcfile") {
                        updated.insert(contentsOf: ["--init-file", bashInit.path], at: 0)
                    }
                    if !updated.contains("-i") {
                        updated.append("-i")
                    }
                    arguments = updated
                }
            }

        case .fish:
            guard !arguments.contains("--no-config") else { return }
            if let xdgDir = ensureFishIntegrationFiles() {
                let existing = environment["XDG_DATA_DIRS"]
                if let existing, !existing.isEmpty {
                    environment["XDG_DATA_DIRS"] = "\(xdgDir.path):\(existing)"
                } else {
                    environment["XDG_DATA_DIRS"] = "\(xdgDir.path):/opt/homebrew/share:/usr/local/share:/usr/share"
                }
            }

        case .pwsh, .sh, .custom:
            break
        }
    }

    private static func ensureZshIntegrationFiles() -> URL? {
        let dir = baseIntegrationDirectory.appendingPathComponent("zsh", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

            let zshenv = """
            # tCosmos non-intrusive zsh integration (never edits user ~/.zshrc)
            _tcosmos_orig_zdotdir="${TCOSMOS_USER_ZDOTDIR:-$HOME}"
            if [[ -f "$_tcosmos_orig_zdotdir/.zshenv" ]]; then
              ZDOTDIR="$_tcosmos_orig_zdotdir" source "$_tcosmos_orig_zdotdir/.zshenv"
            fi
            """
            try zshenv.write(to: dir.appendingPathComponent(".zshenv"), atomically: true, encoding: .utf8)

            let zprofile = """
            _tcosmos_orig_zdotdir="${TCOSMOS_USER_ZDOTDIR:-$HOME}"
            if [[ -f "$_tcosmos_orig_zdotdir/.zprofile" ]]; then
              ZDOTDIR="$_tcosmos_orig_zdotdir" source "$_tcosmos_orig_zdotdir/.zprofile"
            fi
            """
            try zprofile.write(to: dir.appendingPathComponent(".zprofile"), atomically: true, encoding: .utf8)

            let zshrc = """
            _tcosmos_orig_zdotdir="${TCOSMOS_USER_ZDOTDIR:-$HOME}"
            if [[ -n "${TCOSMOS_USER_ZDOTDIR+x}" ]]; then
              export ZDOTDIR="$TCOSMOS_USER_ZDOTDIR"
            else
              unset ZDOTDIR
            fi
            unset TCOSMOS_USER_ZDOTDIR

            if [[ -f "$_tcosmos_orig_zdotdir/.zshrc" ]]; then
              source "$_tcosmos_orig_zdotdir/.zshrc"
            fi

            if [[ -n "${TCOSMOS_HISTFILE:-}" ]]; then
              export HISTFILE="$TCOSMOS_HISTFILE"
              mkdir -p "${HISTFILE:h}" 2>/dev/null || true
              [[ -z "${HISTSIZE:-}" || "${HISTSIZE:-0}" -lt 5000 ]] && HISTSIZE=10000
              [[ -z "${SAVEHIST:-}" || "${SAVEHIST:-0}" -lt 5000 ]] && SAVEHIST=10000
              unsetopt SHARE_HISTORY 2>/dev/null || true
              setopt APPEND_HISTORY INC_APPEND_HISTORY 2>/dev/null || true
            fi

            if [[ -z "${__TCOSMOS_ZSH_HOOKS_INSTALLED:-}" ]]; then
              __TCOSMOS_ZSH_HOOKS_INSTALLED=1
              autoload -Uz add-zsh-hook 2>/dev/null || true

              __tcosmos_urlencode_pwd() {
                local p="$PWD"
                p="${p//\\%/%25}"
                p="${p// /%20}"
                printf '%s' "$p"
              }

              __tcosmos_in_cmd=0

              __tcosmos_precmd() {
                local rc=$?
                if (( __tcosmos_in_cmd )); then
                  printf '\\e]133;D;%d\\a' "$rc"
                  __tcosmos_in_cmd=0
                fi
                printf '\\e]7;file://%s%s\\a' "${HOST:-localhost}" "$(__tcosmos_urlencode_pwd)"
                printf '\\e]133;A\\a'
              }

              __tcosmos_preexec() {
                __tcosmos_in_cmd=1
                printf '\\e]133;C\\a'
              }

              if typeset -f add-zsh-hook >/dev/null 2>&1; then
                add-zsh-hook precmd __tcosmos_precmd
                add-zsh-hook preexec __tcosmos_preexec
              fi
            fi
            """
            try zshrc.write(to: dir.appendingPathComponent(".zshrc"), atomically: true, encoding: .utf8)

            let zlogin = """
            _tcosmos_orig_zdotdir="${ZDOTDIR:-$HOME}"
            if [[ -f "$_tcosmos_orig_zdotdir/.zlogin" ]]; then
              source "$_tcosmos_orig_zdotdir/.zlogin"
            fi
            if [[ -n "${TCOSMOS_HISTFILE:-}" ]]; then
              export HISTFILE="$TCOSMOS_HISTFILE"
            fi
            """
            try zlogin.write(to: dir.appendingPathComponent(".zlogin"), atomically: true, encoding: .utf8)
            return dir
        } catch {
            return nil
        }
    }

    private static func ensureBashIntegrationFile() -> URL? {
        let dir = baseIntegrationDirectory.appendingPathComponent("bash", isDirectory: true)
        let scriptURL = dir.appendingPathComponent("tcosmos-bash-init.sh")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let script = """
            # tCosmos non-intrusive bash integration
            if [[ "${TCOSMOS_BASH_LOGIN:-0}" == "1" ]]; then
              [[ -f /etc/profile ]] && source /etc/profile
              if [[ -f "$HOME/.bash_profile" ]]; then
                source "$HOME/.bash_profile"
              elif [[ -f "$HOME/.bash_login" ]]; then
                source "$HOME/.bash_login"
              elif [[ -f "$HOME/.profile" ]]; then
                source "$HOME/.profile"
              fi
            else
              [[ -f /etc/bashrc ]] && source /etc/bashrc
              [[ -f "$HOME/.bashrc" ]] && source "$HOME/.bashrc"
            fi
            unset TCOSMOS_BASH_LOGIN

            if [[ -n "${TCOSMOS_HISTFILE:-}" ]]; then
              export HISTFILE="$TCOSMOS_HISTFILE"
              mkdir -p "$(dirname "$HISTFILE")" 2>/dev/null || true
              [[ -z "${HISTSIZE:-}" || "${HISTSIZE:-0}" -lt 5000 ]] && HISTSIZE=10000
              [[ -z "${HISTFILESIZE:-}" || "${HISTFILESIZE:-0}" -lt 5000 ]] && HISTFILESIZE=20000
              shopt -s histappend 2>/dev/null || true
            fi

            if [[ -z "${__TCOSMOS_BASH_HOOKED:-}" ]]; then
              __TCOSMOS_BASH_HOOKED=1
              __tcosmos_in_cmd=0

              __tcosmos_preexec() {
                [[ "$BASH_COMMAND" == "__tcosmos_prompt_cmd" ]] && return
                if [[ $__tcosmos_in_cmd -eq 0 ]]; then
                  __tcosmos_in_cmd=1
                  printf '\\e]133;C\\a'
                fi
              }

              __tcosmos_prompt_cmd() {
                local rc=$?
                if [[ $__tcosmos_in_cmd -eq 1 ]]; then
                  printf '\\e]133;D;%d\\a' "$rc"
                  __tcosmos_in_cmd=0
                fi
                if [[ -n "${TCOSMOS_HISTFILE:-}" ]]; then
                  history -a 2>/dev/null || true
                fi
                local p="${PWD//\\%/%25}"
                p="${p// /%20}"
                printf '\\e]7;file://%s%s\\a' "${HOSTNAME:-localhost}" "$p"
                printf '\\e]133;A\\a'
              }

              trap '__tcosmos_preexec' DEBUG
              if [[ -n "${PROMPT_COMMAND:-}" ]]; then
                PROMPT_COMMAND="__tcosmos_prompt_cmd; ${PROMPT_COMMAND}"
              else
                PROMPT_COMMAND="__tcosmos_prompt_cmd"
              fi
            fi
            """
            try script.write(to: scriptURL, atomically: true, encoding: .utf8)
            return scriptURL
        } catch {
            return nil
        }
    }

    private static func ensureFishIntegrationFiles() -> URL? {
        let xdgRoot = baseIntegrationDirectory.appendingPathComponent("fish-xdg", isDirectory: true)
        let vendorDir = xdgRoot.appendingPathComponent("fish/vendor_conf.d", isDirectory: true)
        let scriptURL = vendorDir.appendingPathComponent("tcosmos.fish")
        do {
            try FileManager.default.createDirectory(at: vendorDir, withIntermediateDirectories: true)
            let script = """
            # tCosmos non-intrusive fish integration
            if status is-interactive
              if set -q TCOSMOS_FISH_HISTORY
                set -gx fish_history "$TCOSMOS_FISH_HISTORY"
              end
              function __tcosmos_prompt --on-event fish_prompt
                set -l rc $status
                if set -q __tcosmos_cmd_active
                  printf '\\e]133;D;%d\\a' $rc
                  set -e __tcosmos_cmd_active
                end
                set -l encoded (string replace -a '%' '%25' -- "$PWD" | string replace -a ' ' '%20')
                printf '\\e]7;file://%s%s\\a' (hostname) "$encoded"
                printf '\\e]133;A\\a'
              end

              function __tcosmos_preexec --on-event fish_preexec
                set -g __tcosmos_cmd_active 1
                printf '\\e]133;C\\a'
              end
            end
            """
            try script.write(to: scriptURL, atomically: true, encoding: .utf8)
            return xdgRoot
        } catch {
            return nil
        }
    }
}

import React from "react";
import { ArrowDownCircle, Settings, X } from "lucide-react";
import type { AmbientEffect, AppSettings, BackdropEffect, ClosePolicy } from "../../bridge/types";
import { useAppStore } from "../../stores/appStore";
import { TERMINAL_THEME_LIST } from "../terminal/terminalRegistry";

export const SettingsModal: React.FC = () => {
  const settings = useAppStore((s) => s.settings);
  const updateSettings = useAppStore((s) => s.updateSettings);
  const setModal = useAppStore((s) => s.setModal);
  const appVersion = useAppStore((s) => s.appVersion);
  const updateStatus = useAppStore((s) => s.updateStatus);
  const checkForUpdates = useAppStore((s) => s.checkForUpdates);
  const installAvailableUpdate = useAppStore((s) => s.installAvailableUpdate);

  const isBusy =
    updateStatus.kind === "checking" ||
    updateStatus.kind === "downloading" ||
    updateStatus.kind === "extracting" ||
    updateStatus.kind === "installing";

  const availableRelease =
    updateStatus.kind === "available" ||
    updateStatus.kind === "downloading" ||
    updateStatus.kind === "extracting" ||
    updateStatus.kind === "installing" ||
    updateStatus.kind === "failed"
      ? updateStatus.release
      : null;

  const updateSummary = (() => {
    switch (updateStatus.kind) {
      case "idle":
        return "Checks GitHub Releases (windows-v*) automatically.";
      case "checking":
        return "Checking GitHub Releases...";
      case "upToDate":
        return "You are running the latest Windows release.";
      case "available":
        return `Update available: ${updateStatus.release.tagName}`;
      case "downloading": {
        const pct =
          updateStatus.progress != null ? `${Math.round(updateStatus.progress * 100)}%` : "...";
        return `Downloading ${updateStatus.release.tagName} (${pct})...`;
      }
      case "extracting":
        return `Unpacking ${updateStatus.release.tagName}...`;
      case "installing":
        return `Installing ${updateStatus.release.tagName} and restarting...`;
      case "failed":
        return `Update error: ${updateStatus.message}`;
    }
  })();

  return (
    <div className="modal-backdrop" onClick={() => setModal({ kind: "none" })}>
      <div className="modal-box" onClick={(e) => e.stopPropagation()} role="dialog" aria-label="Settings">
        <div className="modal-header">
          <h2>
            <Settings size={16} />
            <span>tCosmos Settings — Color Profiles &amp; Transparency</span>
          </h2>
          <button className="btn-icon" onClick={() => setModal({ kind: "none" })} title="Close" aria-label="Close">
            <X size={16} />
          </button>
        </div>

        <div className="modal-body">
          <div className="alert-box info">
            Color profiles, fonts, background transparency, and Windows 11 Acrylic/Mica blur apply
            immediately. Right-click any tab or click a pane&apos;s palette icon to theme individual terminals.
          </div>

          <div className="form-field">
            <label>Default Terminal Color Profile (macOS Classic &amp; Developer Themes)</label>
            <div className="theme-swatch-picker large">
              {TERMINAL_THEME_LIST.map((t) => (
                <button
                  key={t.id}
                  className={`theme-swatch-pill ${settings.theme === t.id ? "selected" : ""}`}
                  title={t.label}
                  onClick={() => void updateSettings({ theme: t.id })}
                >
                  <span
                    className="theme-dot-preview"
                    style={{
                      background: t.swatchBg,
                      color: t.swatchFg,
                      borderColor: t.swatchAccent,
                    }}
                  >
                    &gt;_
                  </span>
                  <span>{t.label}</span>
                </button>
              ))}
            </div>
          </div>

          <div
            style={{
              background: "var(--bg-elevated)",
              border: "1px solid var(--border-strong)",
              borderRadius: 8,
              padding: 12,
              display: "flex",
              flexDirection: "column",
              gap: 12,
            }}
          >
            <div style={{ fontWeight: 600, fontSize: 12 }}>
              Transparency &amp; Windows 11 Translucent Backdrop
            </div>

            <div className="form-row">
              <div className="form-field">
                <label>
                  Terminal Background Opacity (keeps text 100% sharp):{" "}
                  <strong className="mono">{Math.round(settings.terminalOpacity * 100)}%</strong>
                </label>
                <input
                  type="range"
                  min={35}
                  max={100}
                  step={1}
                  value={Math.round(settings.terminalOpacity * 100)}
                  onChange={(e) =>
                    void updateSettings({
                      terminalOpacity: Number(e.target.value) / 100,
                      appOpacity: 1.0,
                    })
                  }
                />
              </div>

              <div className="form-field">
                <label>Windows 11 Glass / Blur Backdrop</label>
                <select
                  value={settings.backdropEffect}
                  onChange={(e) => {
                    const effect = e.target.value as BackdropEffect;
                    const patch: Partial<AppSettings> = {
                      backdropEffect: effect,
                      appOpacity: 1.0,
                    };
                    if (effect !== "none" && settings.terminalOpacity >= 0.99) {
                      patch.terminalOpacity = 0.8;
                    }
                    void updateSettings(patch);
                  }}
                >
                  <option value="none">None (Clear Transparency)</option>
                  <option value="acrylic">Acrylic (Frosted Translucent Blur)</option>
                  <option value="mica">Mica (Wallpaper-Tinted Material)</option>
                  <option value="tabbed">Mica Alt / Tabbed</option>
                </select>
              </div>
            </div>

            <label style={{ display: "flex", alignItems: "center", gap: 8 }}>
              <input
                type="checkbox"
                checked={settings.translucentChrome}
                onChange={(e) => {
                  const checked = e.target.checked;
                  const patch: Partial<AppSettings> = { translucentChrome: checked };
                  if (checked && settings.terminalOpacity >= 0.99) {
                    patch.terminalOpacity = 0.8;
                  }
                  void updateSettings(patch);
                }}
              />
              Also make sidebar, tab bar &amp; status bar translucent (follows the opacity slider above)
            </label>

            <div className="form-row">
              <div className="form-field">
                <label>Ambient Terminal Effect</label>
                <select
                  value={settings.ambientEffect ?? "none"}
                  onChange={(e) =>
                    void updateSettings({
                      ambientEffect: e.target.value as AmbientEffect,
                    })
                  }
                >
                  <option value="none">None</option>
                  <option value="snowfall">Snowfall</option>
                </select>
              </div>

              {(settings.ambientEffect ?? "none") !== "none" && (
                <div className="form-field">
                  <label>
                    Effect Intensity:{" "}
                    <strong className="mono">
                      {Math.round((settings.ambientEffectIntensity ?? 0.55) * 100)}%
                    </strong>
                  </label>
                  <input
                    type="range"
                    min={15}
                    max={100}
                    step={5}
                    value={Math.round((settings.ambientEffectIntensity ?? 0.55) * 100)}
                    onChange={(e) =>
                      void updateSettings({
                        ambientEffectIntensity: Number(e.target.value) / 100,
                      })
                    }
                  />
                </div>
              )}
            </div>

            <div className="form-field">
              <label>Renderer Backend</label>
              <select
                value={settings.rendererMode}
                onChange={(e) =>
                  void updateSettings({
                    rendererMode: e.target.value as AppSettings["rendererMode"],
                  })
                }
              >
                <option value="auto">Auto (WebGL when opaque; DOM when transparent)</option>
                <option value="webgl">WebGL Preferred</option>
                <option value="dom">DOM / Canvas Only</option>
              </select>
            </div>
          </div>

          <div className="form-field">
            <label>Font Family</label>
            <input
              className="mono"
              value={settings.fontFamily}
              onChange={(e) => void updateSettings({ fontFamily: e.target.value })}
            />
          </div>

          <div className="form-row">
            <div className="form-field">
              <label>Font Size (px)</label>
              <input
                type="number"
                min={10}
                max={28}
                value={settings.fontSize}
                onChange={(e) =>
                  void updateSettings({
                    fontSize: Math.max(10, Math.min(28, Number(e.target.value) || 11)),
                  })
                }
              />
            </div>
            <div className="form-field">
              <label>Bounded Scrollback Lines</label>
              <input
                type="number"
                min={500}
                max={100000}
                step={500}
                value={settings.scrollbackLines}
                onChange={(e) =>
                  void updateSettings({
                    scrollbackLines: Math.max(
                      500,
                      Math.min(100000, Number(e.target.value) || 10000),
                    ),
                  })
                }
              />
            </div>
          </div>

          <div className="form-row">
            <div className="form-field">
              <label>Default Close Policy</label>
              <select
                value={settings.defaultClosePolicy}
                onChange={(e) =>
                  void updateSettings({ defaultClosePolicy: e.target.value as ClosePolicy })
                }
              >
                <option value="confirmIfActive">Confirm when closing active session</option>
                <option value="alwaysConfirm">Always confirm</option>
                <option value="neverConfirm">Close without confirmation</option>
              </select>
            </div>
            <div className="form-field">
              <label>Sleep Idle Unfocused Tabs</label>
              <select
                value={settings.tabSleepTimeoutMinutes ?? 15}
                onChange={(e) =>
                  void updateSettings({ tabSleepTimeoutMinutes: Number(e.target.value) })
                }
              >
                <option value={0}>Off (Never auto-sleep)</option>
                <option value={5}>After 5 minutes</option>
                <option value={15}>After 15 minutes (Recommended)</option>
                <option value={30}>After 30 minutes</option>
                <option value={60}>After 1 hour</option>
              </select>
            </div>
          </div>

          <label style={{ display: "flex", alignItems: "center", gap: 8 }}>
            <input
              type="checkbox"
              checked={settings.confirmMultilinePaste}
              onChange={(e) => void updateSettings({ confirmMultilinePaste: e.target.checked })}
            />
            Confirm before pasting multi-line text (never appends Enter automatically)
          </label>

          <label style={{ display: "flex", alignItems: "center", gap: 8 }}>
            <input
              type="checkbox"
              checked={settings.copyOnSelect}
              onChange={(e) => void updateSettings({ copyOnSelect: e.target.checked })}
            />
            Copy selection to clipboard automatically
          </label>

          <label style={{ display: "flex", alignItems: "center", gap: 8 }}>
            <input
              type="checkbox"
              checked={settings.restoreWorkspaceOnStart}
              onChange={(e) => void updateSettings({ restoreWorkspaceOnStart: e.target.checked })}
            />
            Restore saved workspace layout &amp; last terminal folders on app start (opens fresh shells, never re-runs prior commands)
          </label>

          <label style={{ display: "flex", alignItems: "center", gap: 8 }}>
            <input
              type="checkbox"
              checked={settings.shellIntegrationEnabled}
              onChange={(e) => void updateSettings({ shellIntegrationEnabled: e.target.checked })}
            />
            Enable Shell Integration (live OSC 7 / 9;9 folder tracking, command status &amp; duration; applies to new sessions without modifying your profile files)
          </label>

          <label style={{ display: "flex", alignItems: "center", gap: 8 }}>
            <input
              type="checkbox"
              checked={settings.separateTerminalHistory}
              onChange={(e) => void updateSettings({ separateTerminalHistory: e.target.checked })}
            />
            Keep separate command history per terminal pane (PowerShell &amp; Git Bash)
          </label>

          <label style={{ display: "flex", alignItems: "center", gap: 8 }}>
            <input
              type="checkbox"
              checked={settings.showShellSyntaxHints}
              onChange={(e) => void updateSettings({ showShellSyntaxHints: e.target.checked })}
            />
            Show active shell syntax clarity bar (e.g. CMD vs PowerShell vs Bash)
          </label>

          <div
            style={{
              background: "var(--bg-elevated)",
              border: "1px solid var(--border-strong)",
              borderRadius: 8,
              padding: 12,
              display: "flex",
              alignItems: "center",
              justifyContent: "space-between",
              gap: 12,
            }}
          >
            <div style={{ display: "flex", flexDirection: "column", gap: 3 }}>
              <div style={{ fontWeight: 600, fontSize: 12 }}>
                Software Updates — <span className="mono">v{appVersion}</span>
              </div>
              <div style={{ fontSize: 11.5, color: "var(--text-secondary)" }}>{updateSummary}</div>
            </div>
            {availableRelease ? (
              <button
                className="btn-primary"
                disabled={isBusy}
                onClick={() => void installAvailableUpdate()}
              >
                <ArrowDownCircle size={13} />
                <span>Install v{availableRelease.version} &amp; Restart</span>
              </button>
            ) : (
              <button
                className="btn-secondary"
                disabled={isBusy}
                onClick={() => void checkForUpdates(true)}
              >
                <span>{updateStatus.kind === "checking" ? "Checking..." : "Check for Updates"}</span>
              </button>
            )}
          </div>
        </div>

        <div className="modal-footer">
          <button className="btn-primary" onClick={() => setModal({ kind: "none" })}>
            Done
          </button>
        </div>
      </div>
    </div>
  );
};

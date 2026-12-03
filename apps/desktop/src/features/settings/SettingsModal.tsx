import React from "react";
import { Settings, X } from "lucide-react";
import type { AppSettings, BackdropEffect, ClosePolicy } from "../../bridge/types";
import { useAppStore } from "../../stores/appStore";
import { TERMINAL_THEME_LIST } from "../terminal/terminalRegistry";

export const SettingsModal: React.FC = () => {
  const settings = useAppStore((s) => s.settings);
  const updateSettings = useAppStore((s) => s.updateSettings);
  const setModal = useAppStore((s) => s.setModal);

  return (
    <div className="modal-backdrop" onClick={() => setModal({ kind: "none" })}>
      <div className="modal-box" onClick={(e) => e.stopPropagation()} role="dialog" aria-label="Settings">
        <div className="modal-header">
          <h2>
            <Settings size={16} />
            <span>tCosmos Settings — Color Profiles &amp; Transparency</span>
          </h2>
          <button className="btn-icon" onClick={() => setModal({ kind: "none" })} aria-label="Close">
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
                    fontSize: Math.max(10, Math.min(28, Number(e.target.value) || 14)),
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
              checked={settings.showShellSyntaxHints}
              onChange={(e) => void updateSettings({ showShellSyntaxHints: e.target.checked })}
            />
            Show active shell syntax clarity bar (e.g. CMD vs PowerShell vs Bash)
          </label>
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

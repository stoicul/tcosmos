import React, { useState } from "react";
import { Plus, Save, Sliders, Trash2, X } from "lucide-react";
import type {
  ClosePolicy,
  EnvironmentBaseMode,
  EnvOverlayOp,
  Profile,
  ShellKind,
} from "../../bridge/types";
import { useAppStore } from "../../stores/appStore";
import { TERMINAL_THEME_LIST } from "../terminal/terminalRegistry";

interface Props {
  initialProfileId?: string | null;
}

export const ProfileEditorModal: React.FC<Props> = ({ initialProfileId }) => {
  const profiles = useAppStore((s) => s.profiles);
  const defaultProfileId = useAppStore((s) => s.defaultProfileId);
  const saveProfile = useAppStore((s) => s.saveProfile);
  const deleteProfile = useAppStore((s) => s.deleteProfile);
  const setModal = useAppStore((s) => s.setModal);

  const existing = profiles.find((p) => p.id === initialProfileId) ?? null;

  const [name, setName] = useState(existing?.name ?? "Custom Shell");
  const [shell, setShell] = useState<ShellKind>(existing?.shell ?? "custom");
  const [explicitExe, setExplicitExe] = useState(
    existing?.executable.type === "explicit"
      ? existing.executable.path
      : existing?.discoveredPath ?? "",
  );
  const [args, setArgs] = useState<string[]>(existing?.args ?? []);
  const [newArg, setNewArg] = useState("");
  const [cwdType, setCwdType] = useState<"home" | "explicit">(
    existing?.cwd.type === "explicit" ? "explicit" : "home",
  );
  const [cwdPath, setCwdPath] = useState(
    existing?.cwd.type === "explicit" ? existing.cwd.path : "",
  );
  const [envBase, setEnvBase] = useState<EnvironmentBaseMode>(
    existing?.environment.base ?? "inherit",
  );
  const [overrides, setOverrides] = useState<EnvOverlayOp[]>(
    existing?.environment.overrides ?? [],
  );
  const [ovOp, setOvOp] = useState<EnvOverlayOp["op"]>("set");
  const [ovName, setOvName] = useState("");
  const [ovVal, setOvVal] = useState("");
  const [accentColor, setAccentColor] = useState(existing?.appearance.accentColor ?? "#38bdf8");
  const [profileTheme, setProfileTheme] = useState(existing?.appearance.theme ?? "midnight-slate");
  const [closePolicy, setClosePolicy] = useState<ClosePolicy>(
    existing?.closePolicy ?? "confirmIfActive",
  );
  const [setAsDefault, setSetAsDefault] = useState(existing?.id === defaultProfileId);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const addArg = () => {
    if (!newArg.trim()) return;
    setArgs([...args, newArg]);
    setNewArg("");
  };

  const addOverride = () => {
    const k = ovName.trim();
    if (!k) return;
    let op: EnvOverlayOp;
    if (ovOp === "remove") {
      op = { op: "remove", name: k };
    } else if (ovOp === "prependPath") {
      op = { op: "prependPath", name: k, entry: ovVal };
    } else if (ovOp === "appendPath") {
      op = { op: "appendPath", name: k, entry: ovVal };
    } else {
      op = { op: "set", name: k, value: ovVal };
    }
    setOverrides([...overrides, op]);
    setOvName("");
    setOvVal("");
  };

  const handleSave = async () => {
    if (!existing?.isBuiltin && !explicitExe.trim()) {
      setError("Enter the full path of the program to run.");
      return;
    }
    setError(null);
    setSaving(true);
    try {
      const id = existing?.id ?? `custom.${Date.now().toString(36)}`;
      const isBuiltin = existing?.isBuiltin ?? false;
      const profile: Profile = {
        schemaVersion: 1,
        id,
        name: name.trim() || "Custom Shell",
        kind: "local",
        shell,
        executable: isBuiltin
          ? existing!.executable
          : { type: "explicit", path: explicitExe.trim() },
        args,
        cwd:
          cwdType === "explicit" && cwdPath.trim()
            ? { type: "explicit", path: cwdPath.trim() }
            : { type: "home" },
        environment: {
          base: envBase,
          overrides,
        },
        integration: existing?.integration ?? "off",
        appearance: {
          theme: profileTheme,
          accentColor,
        },
        closePolicy,
        discoveredPath: existing?.discoveredPath ?? explicitExe.trim(),
        version: existing?.version ?? null,
        available: true,
        isBuiltin,
        wslDistro: existing?.wslDistro ?? null,
      };
      await saveProfile(profile, setAsDefault);
      setModal({ kind: "none" });
    } catch (err) {
      setError(`Could not save the profile: ${err instanceof Error ? err.message : String(err)}`);
    } finally {
      setSaving(false);
    }
  };

  const handleDelete = async () => {
    if (!existing) return;
    const question = existing.isBuiltin
      ? `Reset "${existing.name}" to its defaults, or hide it if it has no changes?`
      : `Delete profile "${existing.name}"?`;
    if (!window.confirm(question)) return;
    try {
      await deleteProfile(existing.id);
      setModal({ kind: "none" });
    } catch (err) {
      setError(`Could not delete the profile: ${err instanceof Error ? err.message : String(err)}`);
    }
  };

  return (
    <div className="modal-backdrop" onClick={() => setModal({ kind: "none" })}>
      <div className="modal-box" onClick={(e) => e.stopPropagation()} role="dialog" aria-label="Profile Editor">
        <div className="modal-header">
          <h2>
            <Sliders size={16} />
            <span>{existing ? `Edit Profile — ${existing.name}` : "New Custom Profile"}</span>
          </h2>
          <button className="btn-icon" onClick={() => setModal({ kind: "none" })} title="Close" aria-label="Close">
            <X size={16} />
          </button>
        </div>

        <div className="modal-body">
          <div className="form-row">
            <div className="form-field">
              <label>Profile Name</label>
              <input value={name} onChange={(e) => setName(e.target.value)} />
            </div>
            <div className="form-field">
              <label>Shell Family</label>
              <select
                value={shell}
                disabled={existing?.isBuiltin}
                onChange={(e) => setShell(e.target.value as ShellKind)}
              >
                <option value="powerShell7">PowerShell 7</option>
                <option value="powerShell51">Windows PowerShell 5.1</option>
                <option value="cmd">Command Prompt (CMD)</option>
                <option value="gitBash">Git Bash</option>
                <option value="wsl">WSL</option>
                <option value="custom">Custom Executable</option>
              </select>
            </div>
          </div>

          <div className="form-field">
            <label>
              Absolute Executable Path {existing?.isBuiltin ? "(discovered via native Windows APIs)" : ""}
            </label>
            <input
              className="mono"
              value={explicitExe}
              disabled={existing?.isBuiltin}
              placeholder="C:\Program Files\PowerShell\7\pwsh.exe"
              onChange={(e) => setExplicitExe(e.target.value)}
            />
          </div>

          <div className="form-field">
            <label>Structured Arguments (each entry encoded safely with MS CRT quoting)</label>
            <div style={{ display: "flex", flexWrap: "wrap", gap: 6 }}>
              {args.map((a, i) => (
                <span
                  key={i}
                  className="shell-badge"
                  style={{ display: "inline-flex", alignItems: "center", gap: 6, padding: "3px 7px" }}
                >
                  {a}
                  <button
                    className="btn-icon"
                    title="Remove argument"
                    style={{ padding: 0 }}
                    onClick={() => setArgs(args.filter((_, idx) => idx !== i))}
                  >
                    <X size={11} />
                  </button>
                </span>
              ))}
            </div>
            <div style={{ display: "flex", gap: 6 }}>
              <input
                className="mono"
                style={{ flex: 1 }}
                placeholder="Add argument, e.g. -NoProfile or /D"
                value={newArg}
                onChange={(e) => setNewArg(e.target.value)}
                onKeyDown={(e) => e.key === "Enter" && addArg()}
              />
              <button className="btn-secondary" onClick={addArg}>
                <Plus size={13} /> Add Arg
              </button>
            </div>
          </div>

          <div className="form-row">
            <div className="form-field">
              <label>Starting Directory</label>
              <select
                value={cwdType}
                onChange={(e) => setCwdType(e.target.value as "home" | "explicit")}
              >
                <option value="home">User Home Directory (Known Folder)</option>
                <option value="explicit">Explicit Path</option>
              </select>
            </div>
            {cwdType === "explicit" && (
              <div className="form-field">
                <label>Explicit Directory Path</label>
                <input
                  className="mono"
                  placeholder="D:\development\project"
                  value={cwdPath}
                  onChange={(e) => setCwdPath(e.target.value)}
                />
              </div>
            )}
          </div>

          <div className="form-row">
            <div className="form-field">
              <label>Environment Base Mode</label>
              <select
                value={envBase}
                onChange={(e) => setEnvBase(e.target.value as EnvironmentBaseMode)}
              >
                <option value="inherit">Inherit (preserve host/dev environment)</option>
                <option value="fresh">Fresh Windows Login (CreateEnvironmentBlock)</option>
                <option value="minimal">Minimal Diagnostic Environment</option>
              </select>
            </div>
            <div className="form-field">
              <label>Close Policy</label>
              <select
                value={closePolicy}
                onChange={(e) => setClosePolicy(e.target.value as ClosePolicy)}
              >
                <option value="confirmIfActive">Confirm if active</option>
                <option value="alwaysConfirm">Always confirm</option>
                <option value="neverConfirm">Never confirm</option>
              </select>
            </div>
          </div>

          <div className="form-field">
            <label>Declarative Environment Overlays (per-session only; never mutates OS)</label>
            {overrides.length > 0 && (
              <table className="data-table">
                <tbody>
                  {overrides.map((ov, i) => (
                    <tr key={i}>
                      <td className="mono">{ov.op}</td>
                      <td className="mono">{ov.name}</td>
                      <td className="mono">
                        {"value" in ov ? ov.value : "entry" in ov ? ov.entry : "<remove>"}
                      </td>
                      <td>
                        <button
                          className="btn-icon"
                          title="Remove environment overlay"
                          onClick={() => setOverrides(overrides.filter((_, idx) => idx !== i))}
                        >
                          <Trash2 size={12} />
                        </button>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
            <div style={{ display: "flex", gap: 6 }}>
              <select value={ovOp} onChange={(e) => setOvOp(e.target.value as EnvOverlayOp["op"])}>
                <option value="set">set</option>
                <option value="remove">remove</option>
                <option value="prependPath">prependPath</option>
                <option value="appendPath">appendPath</option>
              </select>
              <input
                className="mono"
                placeholder="VAR_NAME"
                value={ovName}
                onChange={(e) => setOvName(e.target.value)}
              />
              {ovOp !== "remove" && (
                <input
                  className="mono"
                  style={{ flex: 1 }}
                  placeholder="Value or path entry"
                  value={ovVal}
                  onChange={(e) => setOvVal(e.target.value)}
                />
              )}
              <button className="btn-secondary" onClick={addOverride}>
                <Plus size={13} /> Add
              </button>
            </div>
          </div>

          <div className="form-row">
            <div className="form-field">
              <label>Default Color Profile for this Shell</label>
              <select value={profileTheme} onChange={(e) => setProfileTheme(e.target.value)}>
                {TERMINAL_THEME_LIST.map((t) => (
                  <option key={t.id} value={t.id}>
                    {t.label}
                  </option>
                ))}
              </select>
            </div>
            <div className="form-field" style={{ justifyContent: "flex-end" }}>
              <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between", height: 34 }}>
                <label style={{ display: "flex", alignItems: "center", gap: 8 }}>
                  Tab Accent:
                  <input
                    type="color"
                    value={accentColor}
                    onChange={(e) => setAccentColor(e.target.value)}
                    style={{ width: 32, height: 24, padding: 0, border: "none", background: "transparent" }}
                  />
                </label>
                <label style={{ display: "flex", alignItems: "center", gap: 6 }}>
                  <input
                    type="checkbox"
                    checked={setAsDefault}
                    onChange={(e) => setSetAsDefault(e.target.checked)}
                  />
                  Default profile
                </label>
              </div>
            </div>
          </div>
        </div>

        {error && (
          <div className="alert-box warn modal-error" role="alert">
            {error}
          </div>
        )}

        <div className="modal-footer">
          {existing && (
            <button className="btn-danger" style={{ marginRight: "auto" }} onClick={() => void handleDelete()}>
              <Trash2 size={13} />
              <span>{existing.isBuiltin ? "Reset / Hide Built-in" : "Delete Profile"}</span>
            </button>
          )}
          <button className="btn-secondary" onClick={() => setModal({ kind: "none" })}>
            Cancel
          </button>
          <button className="btn-primary" onClick={() => void handleSave()} disabled={saving}>
            <Save size={13} />
            <span>Save Profile</span>
          </button>
        </div>
      </div>
    </div>
  );
};

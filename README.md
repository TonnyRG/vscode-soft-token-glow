# Soft Token Glow for VS Code

Soft Token Glow is a small, font-agnostic CSS preset for VS Code. It adds a
soft token-colored glow to Monaco editor text through the
Custom UI Style extension.

It does not change your theme. It does not change your font unless you
explicitly ask the script to do so.

## Quick Start

1. Install the VS Code extension `Custom UI Style`
   (`subframe7536.custom-ui-style`).
2. Download or clone this repository.
3. Run PowerShell from the repository root:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\apply-soft-token-glow.ps1 -Preset dreamy
```

4. In VS Code, run `Developer: Reload Window`.

## Rollback

The script creates a backup before it changes anything. To restore the previous
state:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\apply-soft-token-glow.ps1 -Rollback
```

Then run `Developer: Reload Window` in VS Code.

## Presets

| Preset | Use case |
| --- | --- |
| `balanced` | Soft default glow with good readability. |
| `dreamy` | Brighter and more atmospheric. This is closest to the original local setup. |
| `crisp` | Shorter glow radius for sharper long-reading sessions. |

Example:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\apply-soft-token-glow.ps1 -Preset crisp
```

## What The Script Changes

The apply script:

- copies the selected preset to your VS Code user folder as `soft-token-glow.css`;
- adds that CSS file to `custom-ui-style.external.imports`;
- sets `custom-ui-style.external.loadStrategy` to `refetch`;
- creates backups under `soft-token-glow-backups`;
- leaves `workbench.colorTheme` untouched;
- leaves `editor.fontFamily` untouched by default.

If you intentionally want to set a font at the same time, pass `-FontFamily`:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\apply-soft-token-glow.ps1 -Preset dreamy -FontFamily "'Consolas', 'Noto Sans SC', monospace"
```

## Dry Run

Use `-DryRun` to see what the script would change without writing files:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\apply-soft-token-glow.ps1 -Preset dreamy -DryRun
```

## Test

Run the local smoke test before publishing changes:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\test-apply.ps1
```

The test uses a temporary VS Code user directory. It verifies that the apply
script leaves fonts and themes unchanged by default, preserves unrelated Custom
UI Style imports, removes old glow imports, writes the selected preset, and
rolls back exactly.

## Manual Install

You can also install manually:

1. Copy one file from `presets/` to a stable local path.
2. Add its file URI to `custom-ui-style.external.imports` in VS Code settings.
3. Set `custom-ui-style.external.loadStrategy` to `refetch`.
4. Reload the VS Code window.

Example setting:

```json
{
  "custom-ui-style.external.loadStrategy": "refetch",
  "custom-ui-style.external.imports": [
    "file:///C:/Users/you/AppData/Roaming/Code/User/soft-token-glow.css"
  ]
}
```

## Tuning

The glow is controlled by CSS custom properties:

- `--stg-main-*`: default token glow;
- `--stg-comment-*`: softer glow for comments and italic-like tokens;
- `--stg-emphasis-*`: stronger glow for highlighted token groups.

Each layer has a radius (`r`) and alpha (`a`). Larger radius spreads the glow;
higher alpha makes it brighter.

## Known Limits

- Requires Custom UI Style to load external CSS.
- The script rewrites `settings.json` formatting after creating a backup.
  If your file contains comments, they may not be preserved by PowerShell JSON
  serialization.
- Token class numbers such as `mtk8` are theme-dependent, so a preset may look
  slightly different across themes.
- This is CSS injection, so future VS Code or extension changes may require
  selector updates.

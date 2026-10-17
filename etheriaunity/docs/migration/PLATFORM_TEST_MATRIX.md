# Platform test matrix

| Platform / mode | Priority | Required coverage | Current status |
|---|---:|---|---|
| Android portrait | P0 | 390x844-equivalent, notches/safe areas, touch/IME, lifecycle resume, HTTPS cookie session, memory/FPS, cold start, APK size | Not started; Android Keystore adapter added, but no Android package/device test |
| Windows Editor/standalone | P0 | keyboard/mouse, API local and HTTPS, screen scaling, state/error handling, logs | In progress: actual project imports/compiles on Unity 6000.3.26f1 and all 10 EWC1 EditMode cases pass; DPAPI cookie adapter added, but no runtime account scenario or GUI visual review yet |
| Unity Web/WebGL | P1 | same-origin API proxy/cookie, browser console, desktop and mobile browser, touch/pointer, memory | Not started |
| Windows IL2CPP player | P1 | native networking/session persistence, launch scene and package | Not started |
| Linux player | P2 | only if supported by release scope; native networking/input | Not started |

For performance, record device/browser, editor/player version, quality profile, build type, scene, zoom/viewport, cold or warm state, average/P95/P99 frame time, memory peak, terrain bytes, initial load duration, and any dropped/cancelled requests. Targets are measurement goals, not guarantees.

## Shared acceptance scenarios

1. Signed out: health response, login/register validation and friendly API errors.
2. Signed in: restore through the session cookie, select only worlds returned by API, select valid race, bootstrap an owned city, and load its real initial snapshot.
3. Session expiry: 401 returns to sign-in and clears account-specific client state.
4. Safe area/resolution: portrait 390x844 and smaller; desktop landscape; keyboard open does not obscure submission.
5. Build: canonical boot scene is first enabled build scene; editor fixtures are absent from production assets/build.

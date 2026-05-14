# expo chunk hash repro

Minimal reproduction of an [`@expo/metro-config`](https://github.com/expo/expo/tree/main/packages/%40expo/metro-config)
chunk-hashing bug on `expo export --platform web` builds: the entry
chunk's filename hash excludes the resolved child chunk filenames, so
changing a lazy-loaded component's source produces an `entry-*.js` with
**the same filename but different bytes** — which silently breaks any
CDN that long-caches static assets.

## TL;DR

`entry-*.js`'s filename hash is computed against a "stable source"
view built by [`getStableChunkSource`](https://github.com/expo/expo/blob/sdk-55/packages/%40expo/metro-config/src/serializer/serializeChunks.ts#L211),
which omits `computedAsyncModulePaths` (the resolved filenames of
child chunks). The emitted `entry.js` then has the real chunk
filenames substituted back in.

Change a lazy-loaded component → leaf chunk gets a new filename →
`entry.js`'s bytes change to reference the new chunk → **`entry-*.js`'s
filename stays identical** because the filename hash doesn't see those
references.

Same URL, different bytes. CDN-cached old `entry.js` references the
old chunk filename, which the new deploy removed → 404 on dynamic
import → top-level error boundary fires.

## How to reproduce

```bash
yarn install
yarn repro
```

`yarn repro` builds the app, mutates the lazy-loaded component's
source, rebuilds, and compares the two outputs. Expected:

```
build 1 entry: entry-XXXXXXXX...js
build 2 entry: entry-XXXXXXXX...js          ← SAME filename
build 1 heavy: HeavyComponent-AAAAAAAA...js
build 2 heavy: HeavyComponent-BBBBBBBB...js ← DIFFERENT
==> BUG REPRODUCED: same entry URL, different leaf chunk.
  entry bytes sha1, build 1: <hash 1>
  entry bytes sha1, build 2: <hash 2>       ← DIFFERENT bytes
```

The script restores `HeavyComponent.tsx` on exit, so it's idempotent.

## What's needed to trigger

Minimum stack:

- `expo` + `expo-router` + `react-native-web`
- `output: "server"` and `unstable_useServerRendering: true` in `app.json`
- One `React.lazy()` dynamic import

Reproduced on:

| Package | Version | Bug fires |
| --- | --- | --- |
| `@expo/metro-config` | `55.0.9` | yes |
| `@expo/metro-config` | `55.0.21` (latest 55.x) | yes |
| `@expo/metro-config` | `56.0.8` (latest 56.x) | yes by source inspection — `getStableChunkSource` is byte-identical to 55.x |

The bug appears in every released version of `@expo/metro-config` for
both SDK 55 and SDK 56. No `@sentry/*` packages are required — earlier
suspicion that Sentry's debugId injection was involved turned out to
be a red herring.

## Why it matters

Apps using `expo export --platform web` behind a CDN with long
`Cache-Control` (e.g. `max-age=3600`) hit this on most deploys:

1. Deploy 1 emits `entry-X.js` referencing `Foo-A.js`. CDN caches
   `entry-X.js`.
2. Deploy 2 changes something that flips `Foo`'s hash — its source, a
   transitive dep, or non-deterministic bundle ordering. New
   `Foo-B.js` is written; `A.js` is removed. **`entry-X.js`'s filename
   doesn't change**, only its bytes.
3. CDN keeps serving the cached `entry-X.js`. It tells the browser to
   fetch `Foo-A.js` → origin 404 → top-level error boundary fires.

The repro simulates step 2 with a direct edit between two builds.

## Related upstream

- [expo/expo#30203](https://github.com/expo/expo/issues/30203) — original report (`getStableChunkSource` strips moduleId wrappers); closed stale.
- [expo/expo#30224](https://github.com/expo/expo/pull/30224) — community fix; closed unmerged.

## Suggested fix shape

In `@expo/metro-config/src/serializer/serializeChunks.ts`, pass
`computedAsyncModulePaths` into `getStableChunkSource` (or fold the
resolved chunk paths into the filename hash by another mechanism). That
way, when a child chunk's filename changes, the entry's filename
changes too — restoring the "filename uniquely identifies content"
contract that long CDN caching depends on.

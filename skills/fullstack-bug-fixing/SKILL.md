---
name: fullstack-bug-fixing
description: Use when investigating or fixing a bug in a React and Python (FastAPI, Pydantic) app, including Capacitor iOS and Android builds. Covers broken behaviour, lost or zeroed data, silent failures, regressions, and bugs that appear on one platform only.
---

# Full-stack bug fixing

Reproduce. Find the root cause. Test. Fix. Verify. In that order.

Never fix what you have not traced, and never ship what you have not tested. A fix for the symptom comes back.

## 0. Say what "fixed" means

Before touching code, write down two things:

1. **The observable result.** Not "it works" but "the spinner disappears within two seconds of tapping Save and the new row appears".
2. **The exact steps or commands that prove it.**

If you cannot state the goal precisely, you do not understand the bug yet.

**The ratchet.** Each attempt is one commit. Goal met: keep it. Goal not met: revert it and return to step 2 with what you learned; never stack a second fix on a failed one. After three failed attempts, stop and question the design.

## 1. Reproduce

- **Wrong or missing data**: query what is actually stored, not what the API returns. Compare it with the screen. Check several users. Note when it was last written.
- **Wrong behaviour**: follow the reported steps, with the browser console and the server log both open. Every time, or sometimes?

State it in one sentence: "The symptom is X, for Y users, since Z."

If the report cites an error event, quote the exact error, user role and condition before forming a theory. A theory that does not match the quote field for field is a guess.

## 2. Find the root cause

Follow one request across the stack and check, at each boundary, what goes in, what comes out, and whether both sides agree on the shape. Then ask:

1. What writes this data? Find **all** the writers.
2. What changed recently?
3. Can it happen again after the data is repaired?
4. One user, or everyone?

The traps below cause most of the hard ones.

### Partial updates that wipe data (Pydantic)

Models fill defaults for fields the client did not send.

```python
# Wrong: unset fields become defaults
profile.nested = body.nested

# Right: merge only what was sent
profile.nested = profile.nested.model_copy(update=body.nested.model_dump(exclude_unset=True))
```

### Recovery code that drops fields

When stored data no longer matches the model, look at what the `except` branch keeps. Rebuilding an object from its id and a short list of fields silently loses the rest, and the next save makes the loss permanent.

### Stale closures (React)

Async code uses the variables of the render that created it. Use a functional update, `setItems(prev => [...prev, ...data])`, or a ref.

### Responses that arrive out of order (React)

An effect that fetches when its input changes needs a cleanup that cancels the previous request:

```typescript
useEffect(() => {
  const controller = new AbortController()
  fetch(`/api/search?q=${encodeURIComponent(query)}`, { signal: controller.signal })
    .then(r => r.json()).then(setResults)
    .catch(e => { if (e.name !== 'AbortError') throw e })
  return () => controller.abort()
}, [query])
```

### Truthiness on valid values (JavaScript)

`if (record.id && ...)` skips `0` and `""`. Compare with `undefined` or `null`. Optional chaining hides the same kind of bug: `a?.b?.c` turns a missing `a` into a silent `undefined`.

### Mocks with the wrong shape

A mock encodes an assumption about the API. Read the response model first, or mock at the network boundary. Litmus test: if the backend field were renamed, would this test fail? If not, it tests the mock.

### State that is set and never reset

For every `setLoading(true)`, find the matching `false` on every exit path: success, error, early return.

### Works on the web, broken in the app (Capacitor)

The same code crosses web, bridge and native layers, and native errors often reach JavaScript as a promise that never settles.

- **Origins differ**: `capacitor://localhost` on iOS, `https://localhost` on Android. The backend must allow each one.
- **Firebase Auth**: `getAuth()` can hang inside the iOS web view. On native, use `initializeAuth` with `indexedDBLocalPersistence`.
- **"UNIMPLEMENTED"**: the plugin method is not registered natively, often after an upgrade. Rebuild the native project.
- **Permissions**: a denied permission can come back as empty data instead of an error. Check the status explicitly.
- **Old code on the device**: build, then sync, then run. "I deployed and nothing changed" is usually a cache.

Debug on the affected platform, with logging on both sides of the bridge and the native console open.

## 3. Write the failing test

Test the root cause you found, with the shapes that are really stored:

```python
def test_partial_update_keeps_sibling_fields(client):
    client.put("/resource", json={"nested": {"a": 1, "b": 2}})
    client.put("/resource", json={"nested": {"a": 99}})
    data = client.get("/resource").json()["nested"]
    assert data == {"a": 99, "b": 2}
```

Run it and watch it fail. If it passes, you are not testing the bug.

## 4. Fix

The smallest change that makes the test pass. No cleanup, no refactoring, no extra feature. Then run the tests for the files you changed.

## 5. Verify

1. Repair data the bug already damaged, with a script you tested first.
2. Confirm on the running system, using the steps from step 0.
3. Say who was affected, with a number.
4. Confirm the code path that wrote the bad data is the one you fixed.

## Stop and go back to step 2 when

- you are proposing a fix and cannot name the cause
- you catch yourself saying "let me just try"
- you are repairing data without having found what broke it
- the last fix did not work and you are adding another on top

## Credits

The goal-first step draws on Andrej Karpathy's point that language models do best when they iterate toward a specific, measurable goal. Root cause first, failing test first and proof before "done" follow the debugging, test-driven development and verification skills of the [superpowers](https://github.com/obra/superpowers) plugin.

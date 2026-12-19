# Hermes integrate5 (19 Dec 2026)

Basis fork/main 532bb26. Merged wiring Batch1 6d652b02 (/catalog alias +
session links). Fixes: radio preflight fences the initial hop and accepts
content-type case/parameters; remote-file public URLs use any https port
as upstream (private/credential/DNS-pinned fences unchanged);
allowed_private is wired end-to-end from a user-only Settings opt-in
(exact host, https required) through direct voice and the reader on
this phone; it deliberately does not apply to server-side push
relay/endpoint fetches. Opt-in entries are canonicalized (RFC 5952
IPv6, strict DNS labels) and loopback/link-local/metadata/localhost,
non-canonical numeric forms and `[]` are refused; pinned DNS answers
for an opted-in host may never be loopback/link-local/multicast/
metadata, a private name must answer private-only, and a public name
gains no private DNS privilege; APK budget seeding fences (measure-phase cap, APK/AAB
manifest distinction, sudden-shrink update flag); CODEOWNERS verifier
coverage; keystore material removed with always() in release workflows;
wake chip live region wraps the label only; dormant DiscoverKind renamed
DiscoverDirectoryKind.

Not done: PR/merge (owner decision), phone/TalkBack tests, measured size
baseline (still null measure phase), mention dispatch remains dormant.
Ares 5.5.4 is not adopted here: it is prepared for all platforms pending
CI/signed/store gates, and /discard turn content is lost on restart;
compare against upstream only after its release/gates pass.

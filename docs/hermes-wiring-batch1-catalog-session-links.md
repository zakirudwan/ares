# Hermes Prime wiring Batch1 — Fase A `/catalog` alias + session links

Branch `helper/hermes-wiring-20261219`, basis integrate4 `4f415553`.
Graphify dibaca dulu: main-20261219 (baca dulu, bukan cuma simpan),
leaf2 (dormant != wired, trim tes wiring wajib cleanup), integrate4
(4642x15 l10n, Play gate aktif, jangan merge main).

## Yang di-wire (sebelumnya dormant)

- Session links: `NgSessionChipSyntax` + `ngOpenSessionLink` +
  `NgSessionLinksPreference` sudah ada tapi tanpa caller. Sekarang:
  - chip syntax masuk `MarkdownBody.inlineSyntaxes` di `_AssistantBlock`
    hanya saat switch on; off = plain text.
  - `onTapLink` parse `conduit://session/...` → `ngOpenSessionLink`
    dengan opener chat list (`onOpenSessionId`); profil lain ditolak
    dengan toast, tidak pernah switch koneksi/profil. Conduit malformed
    tidak diteruskan ke web-link handler. Off = inert.
  - Switch `NgSessionLinksSetting` (sibling typeset-maths di
    render_settings) terpasang di Settings kategori chat
    (`ng.chat.sessionLinks`), persist `nextgen_session_links_in_chat`,
    default on.
  - Cache invalidation: `ValueListenableBuilder` pada
    `nextGenSessionLinksInChat` me-rebuild reply, dan `sessionLinks`
    masuk hash `look` cache prose — toggle live dua arah, reply lama
    re-render.
- `/catalog` alias: screen command bare `/catalog` membuka
  `NgDiscoverPage` (read-only, navigation only — tidak install, tidak
  dispatch, tidak kirim), pola sama `/kanban`/`/bots`; dengan argumen
  tetap ke gateway. Deeplink `hermes://open/catalog` alias
  `/discover`. Highlight/suggest lewat `kNgScreenSlashCommands`.
- l10n: 3 key baru (`ng_slash_catalog`, `ng_render_session_links`,
  `ng_render_session_links_hint`) x15 locale, gen-l10n aditif saja
  (4642 -> 4645 key/locale).

## Bukan scope

Dispatch mention dan install tidak disentuh. Typeset-maths switch
tetap dormant (belum ada caller). Activity reporting session link
tetap utang eksplisit di `session_link_open.dart`.

## Bukti

- `flutter analyze` penuh: No issues found.
- Targeted: wiring+session_links+slash_local_screens 18/18;
  release_l10n+discover_page+hermes_deeplink 25/25.
- Mutant: cabut chip syntax dari chat_view → tes wiring merah
  (1 failing), restore hijau.
- Tes HP/TalkBack/CI branch: nol sampai push `rust-wiring-ci`.

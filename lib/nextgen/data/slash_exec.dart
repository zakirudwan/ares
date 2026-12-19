// Running a typed `/command` on the gateway from NextGen, the way Kyllene
// and Classic do: `slash.exec` first, then `command.dispatch` only after a
// definite refusal. Rules shared by the chat controller, the composer and
// the highlight.
import '../../src/rust/api/slash_exec.dart' as rust_slash;
import '../nextgen_l10n.dart';
import '../../core/services/ws_client.dart';
import '../../core/widgets/slash_command_highlight.dart';

/// Rust slash-exec plan failed/malformed. Fail-loud, fence at callers.
final class NgSlashExecPlanError extends StateError {
  NgSlashExecPlanError(super.message);
}

bool _hasUnpairedSurrogate(String s) {
  final units = s.codeUnits;
  for (var i = 0; i < units.length; i++) {
    final c = units[i];
    if (c >= 0xd800 && c <= 0xdbff) {
      if (i + 1 >= units.length ||
          units[i + 1] < 0xdc00 ||
          units[i + 1] > 0xdfff) {
        return true;
      }
      i++;
    } else if (c >= 0xdc00 && c <= 0xdfff) {
      return true;
    }
  }
  return false;
}

T _execPlan<T>(T Function() call) {
  try {
    return call();
  } on NgSlashExecPlanError {
    rethrow;
  } catch (_) {
    throw NgSlashExecPlanError('slash exec plan failed');
  }
}

/// Commands NextGen answers itself. They always run, whatever the catalogue
/// says: `/new` and `/reset` start a new chat, `/stop` stops the running turn
/// and a bare `/model` opens the model sheet.
const Set<String> kNgLocalSlashCommands = {'new', 'reset', 'stop', 'model'};

/// Commands that open an Ares screen when typed bare: `/kanban` the board,
/// `/bots` the bots screen, `/catalog` the read-only Discover catalog
/// (navigation only: it installs, sends and dispatches nothing). Always
/// highlighted, listed by the gateway or not; with an argument they go to
/// the gateway like any other command.
Map<String, String> get kNgScreenSlashCommands => {
  'kanban': ngL.ng_slash_kanban,
  'bots': ngL.ng_slash_bots,
  'catalog': ngL.ng_slash_catalog,
};

/// How long a send waits for a catalogue that is still loading before it
/// decides with Classic's fallback set instead.
const Duration kNgSlashCatalogWait = Duration(seconds: 2);

/// How long one `slash.exec` or `command.dispatch` may take (Kyllene's).
const Duration kNgSlashCommandTimeout = Duration(seconds: 60);

/// A typed `/name args` line, split the way the gateway splits it.
class NgSlashLine {
  const NgSlashLine(this.name, this.arg);

  /// Lower-cased, without the slash.
  final String name;

  /// The argument with outer whitespace trimmed; its interior (newlines
  /// included) kept as typed.
  final String arg;

  /// The line as `slash.exec` takes it: no leading slash.
  String get line => arg.isEmpty ? name : '$name $arg';

  /// The command as shown on its card.
  String get label => '/$line';

  bool get isLocal {
    if (_hasUnpairedSurrogate(name)) {
      return kNgLocalSlashCommands.contains(name);
    }
    final code = _execPlan(() => rust_slash.ngSlashLocalCode(name: name));
    if (code != 0 && code != 1) {
      throw NgSlashExecPlanError('ngSlashLocalCode range');
    }
    if ((code == 1) != kNgLocalSlashCommands.contains(name)) {
      throw NgSlashExecPlanError('ngSlashLocalCode payload');
    }
    return code == 1;
  }

  /// The command at the start of [text], parsed with the highlight's token
  /// rule: leading whitespace skipped, a lone `/`, a slash mid-sentence or a
  /// path such as `/usr/bin` is prose (null).
  static NgSlashLine? parse(String text) {
    final token = SlashCommandToken.parse(text);
    if (token == null) return null;
    return NgSlashLine(
      token.name.toLowerCase(),
      text.substring(token.end).trim(),
    );
  }

  /// The command an alias reply names, with the typed argument appended the
  /// way the gateway resolves quick-command aliases.
  NgSlashLine? aliasedTo(String target) {
    final parsed = parse(target.trim().startsWith('/') ? target : '/$target');
    if (parsed == null) return null;
    final args = [parsed.arg, arg].where((a) => a.isNotEmpty).join(' ');
    return NgSlashLine(parsed.name, args);
  }
}

/// `slash.exec` does not exist on this connection (an older gateway). Said
/// once by `-32601`: nothing ran, so the line goes out as a prompt, and later
/// commands on the same socket skip the call. A reconnect forgets it, since
/// the gateway may have been upgraded meanwhile.
int _ngSlashErrorMask(JsonRpcError error) {
  // Surrogate message cannot cross FFI; Dart mask below decides via
  // the non-ASCII decline (surrogates are non-ASCII code units).
  int dartMask() {
    var mask = 0;
    if (error.code == -32601) mask |= 1;
    if (error.reason == null &&
        error.code == 4018 &&
        error.message.contains('use command.dispatch')) {
      mask |= 2;
    }
    if (RegExp(
      r'not a quick/plugin/(?:bundle/)?skill command',
      caseSensitive: false,
    ).hasMatch(error.message)) {
      mask |= 4;
    }
    return mask;
  }

  // Declines: non-ASCII message (Dart regex semantics) or code outside
  // the FFI i32 range.
  final code = error.code;
  if (!error.message.codeUnits.every((c) => c < 128) ||
      (code != null && (code < -2147483648 || code > 2147483647))) {
    return dartMask();
  }
  final mask = _execPlan(
    () => rust_slash.ngSlashErrorMask(
      code: code ?? 0,
      hasReason: error.reason != null,
      message: error.message,
    ),
  );
  if (mask < 0 || mask > 7 || mask != dartMask()) {
    throw NgSlashExecPlanError('ngSlashErrorMask payload');
  }
  return mask;
}

bool ngIsMethodNotFound(JsonRpcError error) =>
    _ngSlashErrorMask(error) & 1 != 0;

/// The TUI gateway's explicit "use command.dispatch for /x" refusal (skills,
/// `/snapshot restore`). It answers before running anything.
bool ngIsDispatchRedirect(JsonRpcError error) =>
    _ngSlashErrorMask(error) & 2 != 0;

/// `command.dispatch` had nothing for the name either.
bool ngIsNotDispatchable(JsonRpcError error) =>
    _ngSlashErrorMask(error) & 4 != 0;

final Expando<bool> _execUnsupported = Expando('nextgen slash.exec missing');

/// Whether [connection] (the live socket, or the gateway when none is
/// exposed) answered `slash.exec` with method-not-found.
bool ngSlashExecUnsupported(Object? connection) =>
    connection != null && _execUnsupported[connection] == true;

void ngMarkSlashExecUnsupported(Object connection) =>
    _execUnsupported[connection] = true;

/// The colour codes a terminal slash worker prints mean nothing on a card.
final RegExp _ansi = RegExp(r'\x1B\[[0-?]*[ -/]*[@-~]');

String ngStripAnsi(String text) {
  if (_hasUnpairedSurrogate(text)) return text.replaceAll(_ansi, '');
  final result = _execPlan(() => rust_slash.ngStripAnsiPlan(text: text));
  if (result != text.replaceAll(_ansi, '')) {
    throw NgSlashExecPlanError('ngStripAnsiPlan payload');
  }
  return result;
}

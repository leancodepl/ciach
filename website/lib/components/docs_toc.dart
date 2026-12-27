import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';
import 'package:jaspr_class_scope/jaspr_class_scope.dart';
import 'package:universal_web/js_interop.dart';
import 'package:universal_web/web.dart' as web;

part 'docs_toc.scopes.dart';

/// The docs table of contents.
///
/// Pre-rendered as plain links and hydrated on the client, where it follows
/// the reader's scroll position and marks the section currently in view.
/// Links carry the page path, because the document's `<base href>` would
/// otherwise resolve a bare `#fragment` against the site root.
@client
@scopedCss
class const DocsToc({
  /// Absolute path of the page the sections live on, e.g. `/docs`.
  required final String path,

  /// The link label of each section by the id of its element, in page order.
  required final Map<String, String> sections,
  super.key,
}) extends StatefulComponent {
  static const _class = _$DocsTocScope;

  /// The link to the section in view; the docs page styles it.
  static final active = _class('active');

  @override
  State<DocsToc> createState() => _DocsTocState();
}

class _DocsTocState() extends State<DocsToc> {
  String? _active;
  JSFunction? _listener;

  /// The window events after which another section can be in view.
  static const _events = ['scroll', 'resize', 'hashchange', 'load'];

  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) {
      return;
    }
    _listener = ((web.Event _) => _schedule()).toJS;
    for (final event in _events) {
      web.window.addEventListener(event, _listener);
    }
    _update();
    // Once more after layout settles, e.g. after the browser scrolled to a
    // fragment on a fresh load.
    _schedule();
  }

  @override
  void dispose() {
    if (_listener case final listener?) {
      for (final event in _events) {
        web.window.removeEventListener(event, listener);
      }
    }
    super.dispose();
  }

  /// Coalesces bursts of scroll events into one measurement per frame.
  void _schedule() {
    if (_scheduled) {
      return;
    }
    _scheduled = true;
    web.window.requestAnimationFrame(
      ((JSNumber _) {
        _scheduled = false;
        _update();
      }).toJS,
    );
  }

  /// The active section is the last one whose top has scrolled into the upper
  /// third of the viewport, the first section before any has, and the last
  /// one once the page is scrolled to the bottom.
  void _update() {
    final threshold = web.window.innerHeight * 0.3;
    final ids = component.sections.keys;
    var active = ids.firstOrNull;
    for (final id in ids) {
      final element = web.document.getElementById(id);
      if (element == null) {
        continue;
      }
      if (element.getBoundingClientRect().top <= threshold) {
        active = id;
      }
    }
    final atBottom =
        web.window.scrollY + web.window.innerHeight >=
        web.document.documentElement!.scrollHeight - 2;
    if (atBottom) {
      active = ids.lastOrNull;
    }
    if (active != _active && mounted) {
      setState(() => _active = active);
    }
  }

  @override
  Component build(BuildContext context) {
    return ul([
      for (final MapEntry(key: id, value: label) in component.sections.entries)
        li([
          a(
            href: '${component.path}#$id',
            classes: id == _active ? DocsToc.active.name : null,
            attributes: id == _active ? const {'aria-current': 'true'} : null,
            [.text(label)],
          ),
        ]),
    ]);
  }
}

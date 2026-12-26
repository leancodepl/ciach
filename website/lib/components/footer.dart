import 'package:ciach_website/components/hero.dart';
import 'package:ciach_website/components/icons.dart';
import 'package:ciach_website/components/section.dart';
import 'package:ciach_website/site.dart';
import 'package:ciach_website/styles.dart';
import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';
import 'package:jaspr_class_scope/jaspr_class_scope.dart';

part 'footer.scopes.dart';

@scopedCss
class const SiteFooter({required final String version, super.key})
    extends StatelessComponent {
  static const _class = _$SiteFooterScope;

  static final _root = _class.root;
  static final _cta = _class('cta');
  static final _ctaInner = _class('cta-inner');
  static final _grid = _class('grid');
  static final _brand = _class('brand');
  static final _bottom = _class('bottom');

  @css
  static List<StyleRule> get styles => [
    css(_root.selector).styles(
      border: .only(top: hairlineSide(borderColor)),
      backgroundColor: bg2Color,
    ),
    css(_cta.selector, [
      css('&').styles(
        padding: const .symmetric(
          vertical: .expression('clamp(4rem, 8vw, 6rem)'),
          horizontal: .zero,
        ),
        border: .only(bottom: hairlineSide(borderColor)),
        backgroundColor: bg2Color,
        raw: {
          'background-image':
              'radial-gradient(50% 60% at 50% 100%, ${accentAlpha(0.12).value}, transparent 70%)',
        },
      ),
      css('& h2')
          .styles(fontSize: const .expression('clamp(1.9rem, 3.6vw, 2.75rem)')),
      css('& p').styles(
        margin: .only(top: 1.rem),
        color: text2Color,
        fontSize: 1.1.rem,
      ),
    ]),
    css(_ctaInner.selector).styles(maxWidth: 40.rem, textAlign: .center),
    css(_grid.selector, [
      css('&').styles(
        display: .grid,
        padding: .symmetric(vertical: 3.5.rem, horizontal: .zero),
        gap: .all(2.5.rem),
      ),
      css('& h3').styles(
        margin: .only(bottom: 0.9.rem),
        color: mutedColor,
        fontFamily: fontMono,
        fontSize: 0.75.rem,
        fontWeight: .w600,
        textTransform: .upperCase,
        letterSpacing: 0.08.em,
      ),
      css('& ul').styles(display: .grid, gap: .all(0.5.rem)),
      css('& li a', [
        css('&').styles(color: text2Color),
        css('&:hover').styles(color: accentColor),
      ]),
      css.media(.all(minWidth: 760.px), [
        css('&').styles(gridTemplate: fractionColumns([1, 1])),
      ]),
      css.media(.all(minWidth: 1000.px), [
        css('&').styles(gridTemplate: fractionColumns([1.6, 1, 1, 1.4])),
      ]),
    ]),
    css('${_brand.selector} p').styles(
      maxWidth: 24.rem,
      margin: .only(top: 1.rem),
      color: text2Color,
      fontSize: 0.95.rem,
    ),
    css(_bottom.selector).styles(
      display: .flex,
      padding: .only(top: 1.5.rem, bottom: 2.rem),
      border: .only(top: hairlineSide(borderColor)),
      flexWrap: .wrap,
      justifyContent: .spaceBetween,
      gap: .all(0.75.rem),
      color: mutedColor,
      fontSize: 0.85.rem,
    ),
    css('${_bottom.selector} a, ${_brand.selector} p a')
        .combine(textLink(text2Color)),
  ];

  @override
  Component build(BuildContext context) {
    return footer(classes: _root.name, [
      section(
        classes: _cta.name,
        attributes: const {'aria-labelledby': 'cta-heading'},
        [
          div(classes: (Utility.container + _ctaInner).name, [
            const h2(id: 'cta-heading', [
              .text('Ready to make the first ciach?'),
            ]),
            div(classes: (Hero.actions + Hero.center).name, ctaButtons()),
          ]),
        ],
      ),
      div(classes: (Utility.container + _grid).name, [
        div(classes: _brand.name, [
          logo(),
          p([
            const .text('Dead code detector for Dart and Flutter. '),
            externalLink(changelogUrl, [.text('v$version')]),
            const .text(', Apache-2.0.'),
          ]),
        ]),
        _links('Project', [
          externalLink(pubUrl, [const .text('pub.dev')]),
          externalLink(repoUrl, [const .text('GitHub')]),
          externalLink(changelogUrl, [const .text('Changelog')]),
          externalLink(issuesUrl, [const .text('Issues')]),
        ]),
        _links('Docs', const [
          a(href: '/docs#install', [.text('Install')]),
          a(href: '/docs#ci', [.text('CI setup')]),
          a(href: '/docs#configuration-file', [.text('Configuration')]),
          a(href: '/docs#faq', [.text('FAQ')]),
        ]),
        _links('LeanCode', [
          externalLink(leancodeUrl, [const .text('leancode.co')]),
          externalLink(patrolUrl, [const .text('Patrol')]),
          externalLink(leancodePackagesUrl, [const .text('More packages')]),
          externalLink(leancodeEstimateUrl, [const .text('Hire our team')]),
        ]),
      ]),
      div(classes: (Utility.container + _bottom).name, [
        p([
          const .text('© 2026 '),
          externalLink(leancodeUrl, [const .text('LeanCode')]),
          const .text('. Apache License 2.0.'),
        ]),
        p([
          const .text('Built with '),
          externalLink('https://jaspr.site', [const .text('Jaspr')]),
          const .text('.'),
        ]),
      ]),
    ]);
  }

  /// A column of [links] under [title].
  static Component _links(String title, List<Component> links) => nav(
    attributes: {'aria-label': title},
    [
      h3([.text(title)]),
      ul([
        for (final link in links) li([link]),
      ]),
    ],
  );
}

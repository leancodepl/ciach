// Types that only a constructor uses, where the constructor is unused but
// report-only, because it is the last one of a class with a `final` field.
// ciach takes these types for unused until it finds that the constructor stays.
// Kept alive from bin/app.dart.

/// Used only as a type from bin/app.dart -> USED, and `code` is read there.
class KeptConstructor {
  /// Never called -> UNUSED, but report-only, so what it names stays.
  KeptConstructor(
    this.code,
    PlainEnum? plain,
    EnhancedEnum? enhanced,
    PartlyUsedEnum? partlyUsed,
  ) {
    print([plain, enhanced?.argument, partlyUsed]);
  }

  final int code;
}

/// Named only by the constructor, and none of its values is used. Removing them
/// all would leave `enum PlainEnum {}` -> report-only.
enum PlainEnum { first, second }

/// Like `PlainEnum` -> report-only, and its value keeps `_enhancedArgument`.
enum EnhancedEnum {
  only(_enhancedArgument);

  const EnhancedEnum(this.argument);

  /// Read by the constructor of `KeptConstructor` -> USED.
  final int argument;
}

const _enhancedArgument = 1;

/// bin/app.dart uses the value `used` -> USED, and `unused` can go -> UNUSED.
enum PartlyUsedEnum { used, unused }

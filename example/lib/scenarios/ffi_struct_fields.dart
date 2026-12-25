// The fields of FFI structs, which native code reads and which define the
// memory layout. Scanned by its own test. Expected findings:
//
// - `Pixel.isBlack` and `Pixel.reset`, which are not fields
// - `Unused`, `UnusedOuter`, `UnusedInner` and `UnusedNode`, as a whole
// - `Lookalike.unread`, in a class that is not an FFI struct

import 'dart:ffi' as ffi;

/// Only `alpha` is read.
final class Pixel extends ffi.Struct {
  @ffi.Uint8()
  external int red, green;

  /// Written, but never read.
  @ffi.Uint8()
  external int blue;

  @ffi.Uint8()
  external int alpha, padding;

  /// Not part of the memory layout.
  static const channels = 4;

  bool get isBlack => red == 0 && green == 0;

  void reset() => red = 0;
}

final class Bits extends ffi.Union {
  @ffi.Int32()
  external int asInt;

  @ffi.Float()
  external double asFloat;
}

typedef AliasedStruct = ffi.Struct;

final class ThroughAlias extends AliasedStruct {
  @ffi.Int32()
  external int value;
}

/// `external` getters and setters declare fields too.
final class Accessors extends ffi.Struct {
  @ffi.Int32()
  external int get width;
  external set width(int value);

  @ffi.Int32()
  external int get height;

  @ffi.Int32()
  external int depth;
}

/// Only the unread field of [Outer] names it.
final class Inner extends ffi.Struct {
  @ffi.Int32()
  external int value;
}

@ffi.Packed(1)
final class Outer extends ffi.Struct {
  external Inner inner;

  @ffi.Array(4)
  external ffi.Array<ffi.Uint8> bytes;

  external ffi.Pointer<Outer> next;
}

/// Only the signature of a native function names it.
final class Argument extends ffi.Struct {
  @ffi.Int32()
  external int value;
}

final class Unused extends ffi.Struct {
  @ffi.Int32()
  external int value;
}

final class UnusedInner extends ffi.Struct {
  @ffi.Int32()
  external int value;
}

final class UnusedOuter extends ffi.Struct {
  external UnusedInner inner;
}

final class UnusedNode extends ffi.Struct {
  external ffi.Pointer<UnusedNode> next;
}

/// Has the name of the class in `dart:ffi`.
base class Struct {}

base class Lookalike extends Struct {
  external int unread;
}

void main() => print(useStructs);

int useStructs(
  ffi.Pointer<Pixel> pixel,
  ffi.Pointer<ffi.NativeFunction<ffi.Void Function(ffi.Pointer<Argument>)>>
  callback,
) {
  pixel.ref.blue = 1;
  return pixel.ref.alpha +
      ffi.sizeOf<Bits>() +
      ffi.sizeOf<ThroughAlias>() +
      ffi.sizeOf<Accessors>() +
      ffi.sizeOf<Outer>() +
      callback.address +
      Lookalike().hashCode;
}

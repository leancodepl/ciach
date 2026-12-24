// Extensions whose names only doc comments mention. Scanned by its own test.

/// Used through a member -> USED; only `stale` is reported.
extension LinkedWithUse on int {
  int alive() => this * 2;
  int stale() => this * 3;
}

/// No member is used -> DOC-ONLY; both members are reported.
extension LinkedWithDeadMembers on int {
  int first() => this + 1;
  int second() => this + 2;
}

/// Doc comments mention its only member as well -> both DOC-ONLY.
extension LinkedWithLinkedMember on int {
  int linked() => this - 1;
}

/// No members -> DOC-ONLY.
extension LinkedEmpty on int {}

/// Links [LinkedWithUse], [LinkedWithDeadMembers],
/// [LinkedWithLinkedMember.linked], [LinkedWithLinkedMember] and
/// [LinkedEmpty], and is called from nowhere -> UNUSED (function).
int useLinkedExtensions() => 21.alive();

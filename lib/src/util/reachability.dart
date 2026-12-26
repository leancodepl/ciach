/// A use of `target`, written inside each of `containers` (a method and its
/// class, say). Removing any container removes the use, so it counts only
/// once all of them are live. No containers: a use from live code.
typedef Use<T> = ({T target, Iterable<T> containers});

/// The [dead] nodes that stay dead: each starts dead, and a use whose
/// containers are all live revives its target. Unlike the `transitive`
/// rounds, this leaves cycles dead.
///
/// This is the linear-time Horn-SAT algorithm of Dowling and Gallier (1984):
/// each use is the clause "containers live -> target live", and each use
/// keeps a count of its containers still dead. It runs in time linear in the
/// uses and their containers, and its result doesn't depend on their order.
Set<T> unreached<T>(Set<T> dead, Iterable<Use<T>> uses) {
  final stillDead = {...dead};
  // Revived nodes whose uses are not counted yet.
  final revived = <T>[];
  void revive(T node) {
    if (stillDead.remove(node)) {
      revived.add(node);
    }
  }

  // For each dead node, the uses written inside it.
  final usesInside = {for (final node in dead) node: <_ContainedUse<T>>[]};
  for (final (:target, :containers) in uses) {
    if (!stillDead.contains(target)) {
      continue;
    }
    final deadContainers = containers.where(stillDead.contains).toSet();
    if (deadContainers.isEmpty) {
      revive(target);
      continue;
    }
    final use = _ContainedUse(target, deadContainers.length);
    for (final container in deadContainers) {
      usesInside[container]!.add(use);
    }
  }

  // Each revived node is taken once; a use counts when its last dead
  // container is revived.
  while (revived.isNotEmpty) {
    final node = revived.removeLast();
    for (final use in usesInside[node]!) {
      if (--use.deadContainers == 0) {
        revive(use.target);
      }
    }
  }
  return stillDead;
}

/// A use of [target] with [deadContainers] containers not revived yet.
final class _ContainedUse<T> {
  _ContainedUse(this.target, this.deadContainers);

  final T target;
  int deadContainers;
}

/// [start] and every node reachable from it through [next], each visited once.
Set<T> reachableFrom<T>(Iterable<T> start, Iterable<T> Function(T node) next) {
  final reached = <T>{};
  final pending = [...start];
  while (pending.isNotEmpty) {
    final node = pending.removeLast();
    if (reached.add(node)) {
      pending.addAll(next(node));
    }
  }
  return reached;
}

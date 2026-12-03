final class RequisitionAccessRevokedException implements Exception {
  const RequisitionAccessRevokedException();

  @override
  String toString() => 'Ya no tienes acceso a esta requisa.';
}

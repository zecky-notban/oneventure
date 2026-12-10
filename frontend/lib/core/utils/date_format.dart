/// Date formatting shared by trip cards, trip details, and the Admin screens.
///
/// Kept in one place so "Mar 4, 2026" is spelled the same on every surface.
const List<String> _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String formatShortDate(DateTime date) =>
    '${_months[date.month - 1]} ${date.day}, ${date.year}';

String formatDateTime(DateTime date) {
  final hour = date.hour.toString().padLeft(2, '0');
  final minute = date.minute.toString().padLeft(2, '0');
  return '${formatShortDate(date)} · $hour:$minute';
}

class Book {
  Book({
    required this.id,
    required this.title,
    this.pageCount = 0,
    this.page = 0,
    this.rightToLeft = false,
    DateTime? added,
    this.opened,
    Set<int>? read,
  })  : added = added ?? DateTime.now(),
        read = read ?? {};

  factory Book.fromJson(Map<String, dynamic> j) => Book(
        id: j['id'] as String,
        title: j['title'] as String,
        pageCount: j['pageCount'] as int? ?? 0,
        page: j['page'] as int? ?? 0,
        rightToLeft: j['rtl'] as bool? ?? false,
        added: DateTime.tryParse(j['added'] as String? ?? ''),
        opened: DateTime.tryParse(j['opened'] as String? ?? ''),
        // Books read before pages were tracked count up to where they were.
        read: j['read'] != null
            ? (j['read'] as List).cast<int>().toSet()
            : {
                if (j['opened'] != null)
                  for (var i = 0; i <= (j['page'] as int? ?? 0); i++) i,
              },
      );

  final String id;
  String title;
  int pageCount;
  int page;
  bool rightToLeft;
  final DateTime added;
  DateTime? opened;

  /// Pages that have stayed on screen long enough to have been read.
  final Set<int> read;

  double get progress =>
      pageCount > 1 && opened != null ? page / (pageCount - 1) : 0;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'pageCount': pageCount,
        'page': page,
        'rtl': rightToLeft,
        'read': read.toList()..sort(),
        'added': added.toIso8601String(),
        if (opened != null) 'opened': opened!.toIso8601String(),
      };
}

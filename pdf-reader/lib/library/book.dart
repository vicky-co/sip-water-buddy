class Book {
  Book({
    required this.id,
    required this.title,
    this.pageCount = 0,
    this.page = 0,
    this.rightToLeft = false,
    DateTime? added,
    this.opened,
  }) : added = added ?? DateTime.now();

  factory Book.fromJson(Map<String, dynamic> j) => Book(
        id: j['id'] as String,
        title: j['title'] as String,
        pageCount: j['pageCount'] as int? ?? 0,
        page: j['page'] as int? ?? 0,
        rightToLeft: j['rtl'] as bool? ?? false,
        added: DateTime.tryParse(j['added'] as String? ?? ''),
        opened: DateTime.tryParse(j['opened'] as String? ?? ''),
      );

  final String id;
  String title;
  int pageCount;
  int page;
  bool rightToLeft;
  final DateTime added;
  DateTime? opened;

  double get progress =>
      pageCount > 1 && opened != null ? page / (pageCount - 1) : 0;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'pageCount': pageCount,
        'page': page,
        'rtl': rightToLeft,
        'added': added.toIso8601String(),
        if (opened != null) 'opened': opened!.toIso8601String(),
      };
}

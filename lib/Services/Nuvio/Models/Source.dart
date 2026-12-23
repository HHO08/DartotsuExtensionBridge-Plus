import '../../../Models/Source.dart';

class NuvioSource extends Source {
  /// The scraper's manifest entry, as JSON text.
  String? scraper;
  String? sourceCodeUrl;

  NuvioSource({
    super.id,
    super.name,
    super.baseUrl,
    super.lang,
    super.iconUrl,
    super.version,
    super.itemType,
    super.repo,
    this.scraper,
    this.sourceCodeUrl,
  });

  NuvioSource.fromJson(super.json)
    : scraper = json['scraper'] as String?,
      sourceCodeUrl = json['sourceCodeUrl'] as String?,
      super.fromJson();

  @override
  Map<String, dynamic> toJson() => super.toJson()
    ..['scraper'] = scraper
    ..['sourceCodeUrl'] = sourceCodeUrl;
}

import '../../../Models/Source.dart';

class StremioSource extends Source {
  /// The add-on manifest, as JSON text.
  String? manifest;

  StremioSource({
    super.id,
    super.name,
    super.baseUrl,
    super.lang,
    super.iconUrl,
    super.version,
    super.itemType,
    super.repo,
    this.manifest,
  });

  StremioSource.fromJson(super.json)
    : manifest = json['manifest'] as String?,
      super.fromJson();

  @override
  Map<String, dynamic> toJson() => super.toJson()..['manifest'] = manifest;
}

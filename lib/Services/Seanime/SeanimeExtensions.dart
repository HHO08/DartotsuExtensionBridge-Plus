import 'dart:convert';

import '../../Extensions/RepoGuard.dart';
import '../../Extensions/SourceMethods.dart';
import '../../Models/Source.dart';
import '../Shared/ScriptRepoBackend.dart';
import 'Models/Source.dart';
import 'SeanimeSourceMethods.dart';

/// Seanime extensions (ported from RyanYuuki/AnymeXExtensionRuntimeBridge).
class SeanimeExtensions extends ScriptRepoExtensions<SeanimeSource> {
  @override
  String get id => 'seanime';

  @override
  String get name => 'Seanime';

  @override
  String get icon =>
      'packages/dartotsu_extension_bridge/assets/images/seanime.svg';

  @override
  Set<RepoFormat> get repoFormats => const {RepoFormat.seanime};

  @override
  List<Source> Function((String body, String repoUrl, ItemType type))
  get parseRepoIsolate => _parse;

  static List<Source> _parse((String, String, ItemType) args) {
    final (body, url, type) = args;
    final wanted = switch (type) {
      ItemType.anime => 'onlinestream-provider',
      ItemType.manga => 'manga-provider',
      ItemType.novel => null,
    };
    if (wanted == null) return const [];
    final decoded = jsonDecode(body);
    return [
      for (final entry in decoded is List ? decoded : [decoded])
        if (entry is Map && entry['type'] == wanted)
          SeanimeSource.fromJson({
            ...Map<String, dynamic>.from(entry),
            'repo': url,
            'itemType': type.index,
          }),
    ];
  }

  @override
  Future<SeanimeSource> download(SeanimeSource source) async {
    var s = source;
    if ((s.payload ?? '').isEmpty && (s.manifestUri ?? '').isNotEmpty) {
      final manifest = Map<String, dynamic>.from(
        jsonDecode(await fetchText(s.manifestUri!)) as Map,
      );
      s = SeanimeSource.fromJson({
        ...manifest,
        'repo': source.repo,
        'itemType': source.itemType!.index,
      });
    }
    if ((s.payload ?? '').isEmpty && (s.payloadUri ?? '').isNotEmpty) {
      s.payload = await fetchText(s.payloadUri!);
    }
    if ((s.payload ?? '').isEmpty) {
      throw Exception('${s.name} has no code to install');
    }
    return s;
  }

  @override
  SeanimeSource Function(Map<String, dynamic>) get sourceFromJson =>
      SeanimeSource.fromJson;

  @override
  (Type, SourceMethods Function(Source)) get sourceMethodFactories =>
      (SeanimeSource, (source) => SeanimeSourceMethods(source));

  @override
  Set<String> get schemes => {'seanime'};
}

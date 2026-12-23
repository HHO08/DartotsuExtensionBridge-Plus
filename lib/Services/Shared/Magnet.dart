/// Magnet links for the torrent streams of Stremio add-ons and Nuvio scrapers.
library;

/// Used when a stream names no tracker of its own: with DHT alone the metadata
/// can take longer than the player waits for it.
const _fallbackTrackers = [
  'udp://tracker.opentrackr.org:1337/announce',
  'udp://open.demonii.com:1337/announce',
  'udp://open.stealth.si:80/announce',
  'udp://tracker.torrent.eu.org:451/announce',
  'udp://exodus.desync.com:6969/announce',
];

/// Builds a magnet link for [infoHash].
///
/// [sources] is the Stremio `sources` list (`tracker:<url>` and `dht:<hash>`)
/// or plain tracker URLs. [fileIndex] and [fileName] say which file of a season
/// pack to play; they travel as `so` (BEP 53) and `x.fn`, which torrent clients
/// that do not know them ignore.
String buildMagnet(
  String infoHash, {
  String? name,
  List<String> sources = const [],
  int? fileIndex,
  String? fileName,
}) {
  final trackers = <String>{
    for (final source in sources)
      if (source.startsWith('tracker:'))
        source.substring('tracker:'.length)
      else if (source.contains('://'))
        source,
  };
  if (trackers.isEmpty) trackers.addAll(_fallbackTrackers);

  return [
    'magnet:?xt=urn:btih:${infoHash.trim().toLowerCase()}',
    if (name != null && name.isNotEmpty)
      'dn=${Uri.encodeComponent(name.split('\n').first.trim())}',
    for (final tracker in trackers) 'tr=${Uri.encodeComponent(tracker)}',
    if (fileIndex != null && fileIndex >= 0) 'so=$fileIndex',
    if (fileName != null && fileName.isNotEmpty)
      'x.fn=${Uri.encodeComponent(fileName)}',
  ].join('&');
}

/// Stable names are persisted in settings.json.
enum MapBackground {
  /// "Radkarte", the default (#315): streets and paths coloured by cycling
  /// comfort. It replaced the former "standard" map.
  cyclingRating,

  /// The OpenStreetMap vector map (OSM Liberty) without MunichWays changes.
  osm,
  aerial,
}

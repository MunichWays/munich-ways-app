import 'package:latlong2/latlong.dart';

class Place {
  final String? displayName;
  final LatLng latLng;

  /// The address of a renamed place; null while [displayName] still has it.
  final String? address;
  final int? favoriteOrder;
  final List<String> alternativeNames;
  // Transient structured search data; persisted places already have resolved coordinates.
  final Map<String, String> searchAddress;

  Place(
    this.displayName,
    this.latLng, {
    this.address,
    this.favoriteOrder,
    this.searchAddress = const {},
    List<String> alternativeNames = const [],
  }) : alternativeNames = List.unmodifiable(alternativeNames);

  Place withFavoriteOrder(int? order) => Place(displayName, latLng,
      address: address,
      favoriteOrder: order,
      alternativeNames: alternativeNames);

  /// Keeps the address visible under the new name. A previous name without
  /// comma or number was itself chosen by the user and is no address.
  Place renamed(String name) {
    final previous = displayName;
    final knownAddress = address ??
        (previous != null && previous.contains(RegExp(r'[,\d]'))
            ? previous
            : null);
    return Place(name, latLng,
        address: knownAddress == name ? null : knownAddress,
        favoriteOrder: favoriteOrder,
        alternativeNames: alternativeNames);
  }

  Map<String, dynamic> toJson() => {
        'displayName': displayName,
        'latLng': latLng,
        if (address != null) 'address': address,
        if (favoriteOrder != null) 'favoriteOrder': favoriteOrder,
        if (alternativeNames.isNotEmpty) 'alternativeNames': alternativeNames,
      };

  Place.fromJson(Map<String, dynamic> json)
      : searchAddress = const {},
        displayName = json['displayName'] as String?,
        latLng = LatLng.fromJson(json['latLng']),
        address = json['address'] as String?,
        favoriteOrder = json['favoriteOrder'] as int?,
        alternativeNames = List.unmodifiable(
          (json['alternativeNames'] as List? ?? const []).whereType<String>(),
        );

  @override
  String toString() {
    return 'Place{displayName: $displayName}';
  }

  @override
  bool operator ==(Object other) =>
      other is Place &&
      displayName == other.displayName &&
      latLng == other.latLng;

  @override
  int get hashCode => Object.hash(displayName, latLng);
}

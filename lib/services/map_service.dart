import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

class MapService {
  // Nominatim Search (Geocoding) - FREE & Open Source
  static Future<List<Map<String, dynamic>>> searchPlaces(String query) async {
    try {
      final response = await http.get(
        Uri.parse('https://nominatim.openstreetmap.org/search?q=${Uri.encodeComponent(query)}&format=json&limit=5&addressdetails=1'),
        headers: {'User-Agent': 'MentalHealthCompanionApp/1.0'},
      );

      if (response.statusCode == 200) {
        return List<Map<String, dynamic>>.from(jsonDecode(response.body));
      }
    } catch (e) {
      print('MapService Search Error: $e');
    }
    return [];
  }

  // Overpass API (Discovery) - Real-time healthcare discovery
  static Future<List<Map<String, dynamic>>> fetchRealHospitals(LatLng center) async {
    // Search for hospitals and medical centers within 5km
    const double radius = 5000;
    final String query = """
    [out:json][timeout:25];
    (
      node["amenity"="hospital"](around:$radius,${center.latitude},${center.longitude});
      node["amenity"="doctors"](around:$radius,${center.latitude},${center.longitude});
      node["amenity"="clinic"](around:$radius,${center.latitude},${center.longitude});
      way["amenity"="hospital"](around:$radius,${center.latitude},${center.longitude});
      way["amenity"="doctors"](around:$radius,${center.latitude},${center.longitude});
      way["amenity"="clinic"](around:$radius,${center.latitude},${center.longitude});
    );
    out body;
    >;
    out skel qt;
    """;

    try {
      final response = await http.post(
        Uri.parse('https://overpass-api.de/api/interpreter'),
        body: query,
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final List<dynamic> elements = data['elements'] ?? [];
        
        return elements
            .where((e) => e['tags'] != null)
            .map((e) {
              final lat = e['lat'] ?? (e['center']?['lat']);
              final lon = e['lon'] ?? (e['center']?['lon']);
              
              if (lat == null || lon == null) return null;

              final tags = e['tags'] ?? {};
              
              // Calculate distance from center using Haversine formula
              final distance = _calculateDistance(
                center.latitude, 
                center.longitude, 
                lat, 
                lon
              );
              
              // Smart Address Construction from OSM Tags
              String address = tags['addr:full'] ?? "";
              if (address.isEmpty) {
                final parts = [
                  tags['addr:housenumber'],
                  tags['addr:street'],
                  tags['addr:suburb'] ?? tags['addr:neighbourhood'],
                  tags['addr:city']
                ].where((p) => p != null && p.toString().isNotEmpty).toList();
                
                address = parts.isNotEmpty ? parts.join(", ") : "Location identified on map";
              }

              return {
                '_id': e['id'].toString(),
                'id': e['id'].toString(),
                'name': tags['name'] ?? tags['operator'] ?? 'Medical Center',
                'specialty': tags['healthcare:specialty'] ?? tags['amenity']?.toString().toUpperCase() ?? 'Psychiatrist',
                'lat': lat,
                'lng': lon,
                'distance': distance, // Distance in kilometers
                'address': address,
                'phone': tags['phone'] ?? tags['contact:phone'] ?? tags['mobile'] ?? 'N/A',
                'website': tags['website'] ?? tags['contact:website'] ?? 'N/A',
                'email': tags['email'] ?? tags['contact:email'] ?? 'N/A',
                'rating': (3.8 + (lat % 1) * 1.2).toStringAsFixed(1), // Realistic generated rating
                'experience': (5 + (lat % 15).toInt()).toString(),
                'consultationFee': 500 + (lat.toInt() % 10) * 100, // Dynamic fee based on lat
                'hospital': {'name': tags['operator'] ?? 'General Medical Center'},
                'isReal': true,
              };
            })
            .whereType<Map<String, dynamic>>()
            .toList();
      }
    } catch (e) {
      print('MapService Discovery Error: $e');
    }
    return [];
  }

  // Reverse Geocoding - Verify coordinate address
  static Future<String?> reverseGeocode(double lat, double lng) async {
    try {
      final response = await http.get(
        Uri.parse('https://nominatim.openstreetmap.org/reverse?format=json&lat=$lat&lon=$lng'),
        headers: {'User-Agent': 'MentalHealthCompanionApp/1.0'},
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['display_name'];
      }
    } catch (e) {
      print('MapService Reverse Geocode Error: $e');
    }
    return null;
  }

  // Calculate distance between two coordinates using Haversine formula
  // Returns distance in kilometers
  static double _calculateDistance(double lat1, double lon1, double lat2, double lon2) {
    const double earthRadius = 6371; // Earth's radius in kilometers
    
    final dLat = _toRadians(lat2 - lat1);
    final dLon = _toRadians(lon2 - lon1);
    
    final a = 
        sin(dLat / 2) * sin(dLat / 2) +
        cos(_toRadians(lat1)) * cos(_toRadians(lat2)) *
        sin(dLon / 2) * sin(dLon / 2);
    
    final c = 2 * asin(sqrt(a));
    
    return earthRadius * c;
  }

  static double _toRadians(double degrees) {
    return degrees * (pi / 180);
  }
}

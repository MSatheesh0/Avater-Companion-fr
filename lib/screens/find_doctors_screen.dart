import 'dart:convert';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import '../services/localization_service.dart';
import '../services/map_service.dart';
import 'book_appointment_screen.dart';
import 'package:iconsax/iconsax.dart';
import 'dart:ui' as ui;
import 'package:lottie/lottie.dart' hide Marker;

class FindDoctorsScreen extends StatefulWidget {
  const FindDoctorsScreen({super.key});

  @override
  State<FindDoctorsScreen> createState() => _FindDoctorsScreenState();
}

class _FindDoctorsScreenState extends State<FindDoctorsScreen> {
  List<dynamic> _doctors = [];
  bool _isLoading = false;
  bool _isVerifying = false;
  String? _verifiedAddress;
  bool _showMap = true;
  LatLng? _userLocation;
  String? _errorMessage;
  bool _permissionAsked = false;
  String? _selectedLocationName;
  final MapController _mapController = MapController();
  final TextEditingController _searchController = TextEditingController();
  List<Map<String, dynamic>> _searchResults = [];
  bool _isSearching = false;
  Timer? _debounce;
  String _sortBy = 'distance'; // 'distance' or 'rating'

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _showLocationOptionsDialog();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String query) {
    if (_debounce?.isActive ?? false) _debounce!.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () async {
      if (query.isEmpty) {
        setState(() => _searchResults = []);
        return;
      }
      
      setState(() => _isSearching = true);
      final results = await MapService.searchPlaces(query);
      setState(() {
        _searchResults = results;
        _isSearching = false;
      });
    });
  }

  Future<void> _selectSearchResult(Map<String, dynamic> result) async {
    final lat = double.parse(result['lat']);
    final lon = double.parse(result['lon']);
    final newLoc = LatLng(lat, lon);
    
    setState(() {
      _userLocation = newLoc;
      _selectedLocationName = result['display_name'].split(',')[0];
      _searchResults = [];
      _isLoading = true;
    });

    FocusScope.of(context).unfocus();
    _searchController.text = _selectedLocationName!;
    
    _mapController.move(newLoc, 13.0);
    await _fetchNearbyDoctors(lat, lon);
  }

  Future<void> _showLocationOptionsDialog() async {
    if (_permissionAsked) return;
    _permissionAsked = true;

    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Global Help Explorer'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Find real-time medical centers, psychiatrists, and help globally.'),
            const SizedBox(height: 20),
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: Colors.blue[50], shape: BoxShape.circle),
                child: const Icon(Icons.my_location, color: Colors.blue),
              ),
              title: const Text('My Current Location'),
              subtitle: const Text('Real-time GPS discovery'),
              onTap: () => Navigator.pop(context, 'gps'),
            ),
            const Divider(),
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: Colors.green[50], shape: BoxShape.circle),
                child: const Icon(Icons.language, color: Colors.green),
              ),
              title: const Text('Search Any City'),
              subtitle: const Text('Discover help worldwide'),
              onTap: () => Navigator.pop(context, 'search'),
            ),
          ],
        ),
      ),
    );

    if (result == 'gps') {
      await _useGPSLocation();
    } else if (result == 'search') {
      setState(() {
        _userLocation ??= const LatLng(20.5937, 78.9629); 
      });
    }
  }

  Future<void> _useGPSLocation() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.deniedForever ||
          permission == LocationPermission.denied) {
        setState(() {
          _isLoading = false;
          _userLocation ??= const LatLng(20.5937, 78.9629);
        });
        return;
      }

      Position position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );

      setState(() {
        _userLocation = LatLng(position.latitude, position.longitude);
        _selectedLocationName = "Current Location";
      });

      await _fetchNearbyDoctors(position.latitude, position.longitude);
    } catch (e) {
      debugPrint('Error getting GPS location: $e');
      setState(() => _isLoading = false);
    }
  }

  Future<void> _fetchNearbyDoctors(double lat, double lng) async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final realDoctors = await MapService.fetchRealHospitals(LatLng(lat, lng));

      setState(() {
        _doctors = realDoctors;
        _sortDoctors(); // Sort after fetching
        _isLoading = false;
        _showMap = true;
      });
    } catch (e) {
      debugPrint('Error fetching doctors: $e');
      setState(() {
        _errorMessage = 'Discovery failed. Please try again.';
        _isLoading = false;
      });
    }
  }

  void _sortDoctors() {
    if (_sortBy == 'distance') {
      // Sort by distance ascending (closest first)
      _doctors.sort((a, b) {
        final distA = a['distance'] ?? double.maxFinite;
        final distB = b['distance'] ?? double.maxFinite;
        return distA.compareTo(distB);
      });
    } else {
      // Sort by rating descending (highest first)
      _doctors.sort((a, b) {
        final ratingA = a['rating'] ?? 0.0;
        final ratingB = b['rating'] ?? 0.0;
        return ratingB.compareTo(ratingA);
      });
    }
  }

  void _toggleSort() {
    setState(() {
      _sortBy = _sortBy == 'distance' ? 'rating' : 'distance';
      _sortDoctors();
    });
  }

  void _verifyLocation(double lat, double lng) async {
    setState(() {
      _isVerifying = true;
      _verifiedAddress = null;
    });

    final address = await MapService.reverseGeocode(lat, lng);
    
    setState(() {
      _verifiedAddress = address;
      _isVerifying = false;
    });
  }

  void _openExternalSearch(String name, String type) async {
    final query = Uri.encodeComponent('$name $type');
    final googleUrl = Uri.parse('https://www.google.com/search?q=$query');

    if (await canLaunchUrl(googleUrl)) {
      await launchUrl(googleUrl, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: _buildSearchField(context),
        backgroundColor: Colors.transparent,
        flexibleSpace: ClipRRect(
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
            child: Container(color: Theme.of(context).scaffoldBackgroundColor.withOpacity(0.7)),
          ),
        ),
        actions: [
          if (_userLocation != null && _doctors.isNotEmpty) ...[
            IconButton(
              icon: Icon(
                _sortBy == 'distance' ? Iconsax.sort : Iconsax.star,
                color: Theme.of(context).colorScheme.primary,
              ),
              tooltip: _sortBy == 'distance' ? 'Sort by Rating' : 'Sort by Distance',
              onPressed: _toggleSort,
            ),
            IconButton(
              icon: Icon(_showMap ? Iconsax.menu_1 : Iconsax.map_1, color: Theme.of(context).colorScheme.primary),
              onPressed: () => setState(() => _showMap = !_showMap),
            ),
          ] else if (_userLocation != null)
            IconButton(
              icon: Icon(_showMap ? Iconsax.menu_1 : Iconsax.map_1, color: Theme.of(context).colorScheme.primary),
              onPressed: () => setState(() => _showMap = !_showMap),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: Stack(
        children: [
          _buildMainContent(isDark),
          if (_searchResults.isNotEmpty) _buildSearchResultsOverlay(isDark),
          if (_isLoading) _buildLoadingOverlay(),
        ],
      ),
    );
  }

  Widget _buildSearchField(BuildContext context) {
    return Container(
      height: 46,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface.withOpacity(0.8),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Theme.of(context).dividerColor.withOpacity(0.1)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: TextField(
        controller: _searchController,
        onChanged: _onSearchChanged,
        textAlignVertical: TextAlignVertical.center,
        style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontSize: 15),
        decoration: InputDecoration(
          hintText: 'Search city or area...',
          hintStyle: TextStyle(color: Theme.of(context).colorScheme.onSurface.withOpacity(0.4), fontSize: 14),
          prefixIcon: Icon(Iconsax.search_normal, color: Theme.of(context).colorScheme.primary, size: 20),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 10),
          suffixIcon: _searchController.text.isNotEmpty 
            ? IconButton(
                icon: Icon(Iconsax.close_circle, color: Theme.of(context).colorScheme.onSurface.withOpacity(0.4), size: 18),
                onPressed: () {
                  _searchController.clear();
                  setState(() => _searchResults = []);
                },
              )
            : null,
        ),
      ),
    );
  }

  Widget _buildSearchResultsOverlay(bool isDark) {
    return Positioned(
      top: MediaQuery.of(context).padding.top + kToolbarHeight,
      left: 10,
      right: 10,
      child: Material(
        elevation: 10,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(15)),
        color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
        child: Container(
          constraints: const BoxConstraints(maxHeight: 350),
          decoration: BoxDecoration(
            border: Border.all(color: Colors.grey.withOpacity(0.2)),
            borderRadius: const BorderRadius.vertical(bottom: Radius.circular(15)),
          ),
          child: _isSearching 
            ? const Padding(
                padding: EdgeInsets.all(16.0),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
            : ListView.separated(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: _searchResults.length,
                separatorBuilder: (context, index) => Divider(height: 1, color: Colors.grey.withOpacity(0.1)),
                itemBuilder: (context, index) {
                  final result = _searchResults[index];
                  return ListTile(
                    visualDensity: VisualDensity.compact,
                    leading: const Icon(Icons.location_on, size: 20, color: Color(0xFF06B6D4)),
                    title: Text(
                      result['display_name'],
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: isDark ? Colors.white : Colors.black87),
                    ),
                    onTap: () => _selectSearchResult(result),
                  );
                },
              ),
        ),
      ),
    );
  }

  Widget _buildLoadingOverlay() {
    return Positioned.fill(
      child: Container(
        color: Colors.white.withOpacity(0.3),
        child: const Center(
          child: CircularProgressIndicator(color: Color(0xFF06B6D4)),
        ),
      ),
    );
  }

  Widget _buildMainContent(bool isDark) {
    if (_userLocation == null) {
      return _buildWelcomeScreen();
    }
    
    final l10n = AppLocalizations.of(context);
    return _showMap ? _buildMapView(l10n) : _buildListView(l10n, isDark);
  }

  Widget _buildMapView(AppLocalizations l10n) {
    return Stack(
      children: [
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCenter: _userLocation!,
            initialZoom: 13.0,
            minZoom: 3.0,
            maxZoom: 18.0,
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://{s}.basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}{r}.png',
              subdomains: const ['a', 'b', 'c', 'd'],
              userAgentPackageName: 'com.example.mentalhealth',
              retinaMode: RetinaMode.isHighDensity(context),
            ),
            MarkerLayer(
              markers: [
                Marker(
                  point: _userLocation!,
                  width: 50,
                  height: 50,
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.blue.withOpacity(0.2),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.blue, width: 2),
                    ),
                    child: const Center(child: Icon(Icons.person, color: Colors.blue, size: 20)),
                  ),
                ),
                ..._doctors.map((doctor) {
                  final lat = doctor['lat'];
                  final lng = doctor['lng'];

                  return Marker(
                    point: LatLng(lat, lng),
                    width: 50,
                    height: 50,
                    child: GestureDetector(
                      onTap: () => _showDoctorBottomSheet(doctor),
                      child: Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              color: const Color(0xFF06B6D4),
                              borderRadius: BorderRadius.circular(10),
                              boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)],
                            ),
                            child: const Icon(Icons.medical_services, color: Colors.white, size: 20),
                          ),
                          CustomPaint(
                            painter: TrianglePainter(color: const Color(0xFF06B6D4)),
                            size: const Size(10, 6),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ],
            ),
          ],
        ),
        Positioned(
          top: MediaQuery.of(context).padding.top + kToolbarHeight + 10,
          right: 10,
          child: Column(
            children: [
              _buildMapFab(Icons.my_location, _useGPSLocation, 'current_loc'),
              const SizedBox(height: 10),
              _buildMapFab(Icons.refresh, () => _fetchNearbyDoctors(_mapController.camera.center.latitude, _mapController.camera.center.longitude), 'refresh'),
            ],
          ),
        ),
        if (_doctors.isNotEmpty)
          Positioned(
            bottom: 30,
            left: 20,
            right: 20,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(30),
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface.withOpacity(0.8),
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(color: Theme.of(context).dividerColor.withOpacity(0.1)),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.1),
                        blurRadius: 20,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.secondary.withOpacity(0.2),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Iconsax.global, color: Theme.of(context).colorScheme.secondary, size: 16),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        '${_doctors.length} medical centers discovered nearby',
                        style: TextStyle(
                          fontWeight: FontWeight.w600, 
                          fontSize: 14, 
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildMapFab(IconData icon, VoidCallback onPressed, String tag) {
    return FloatingActionButton.small(
      heroTag: tag,
      onPressed: onPressed,
      backgroundColor: Colors.white,
      elevation: 4,
      child: Icon(icon, color: const Color(0xFF06B6D4), size: 20),
    );
  }

  Widget _buildListView(AppLocalizations l10n, bool isDark) {
    if (_doctors.isEmpty) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.search_rounded, size: 60, color: Colors.grey),
            SizedBox(height: 12),
            Text('No medical centers in view', style: TextStyle(color: Colors.grey)),
          ],
        ),
      );
    }

    return Column(
      children: [
        // Sort indicator
        Container(
          margin: EdgeInsets.only(
            left: 16,
            right: 16,
            top: MediaQuery.of(context).padding.top + kToolbarHeight + 10,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primary.withOpacity(0.1),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Theme.of(context).colorScheme.primary.withOpacity(0.2)),
          ),
          child: Row(
            children: [
              Icon(
                _sortBy == 'distance' ? Iconsax.routing : Iconsax.star,
                color: Theme.of(context).colorScheme.primary,
                size: 18,
              ),
              const SizedBox(width: 8),
              Text(
                _sortBy == 'distance' 
                    ? 'Sorted by Distance (Nearest First)' 
                    : 'Sorted by Rating (Highest First)',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.only(left: 16, right: 16, top: 10, bottom: 20),
            itemCount: _doctors.length,
            itemBuilder: (context, index) {
              final doctor = _doctors[index];
              final distance = doctor['distance'];
              final distanceText = distance != null 
                  ? distance < 1 
                      ? '${(distance * 1000).toStringAsFixed(0)}m away'
                      : '${distance.toStringAsFixed(1)}km away'
                  : '';
              
              return Container(
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 10)],
                  border: Border.all(color: Colors.grey.withOpacity(0.1)),
                ),
                child: ListTile(
                  contentPadding: const EdgeInsets.all(16),
                  leading: Container(
                    width: 50, height: 50,
                    decoration: BoxDecoration(color: const Color(0xFF06B6D4).withOpacity(0.1), borderRadius: BorderRadius.circular(15)),
                    child: const Icon(Icons.local_hospital_rounded, color: Color(0xFF06B6D4)),
                  ),
                  title: Text(doctor['name'], style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(doctor['specialty'] ?? 'Medical Center', style: TextStyle(color: Colors.grey[600], fontSize: 13)),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          const Icon(Icons.star, color: Colors.amber, size: 16),
                          Text(' ${doctor['rating']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                          const SizedBox(width: 10),
                          if (distanceText.isNotEmpty) ...[
                            Icon(Iconsax.location5, size: 14, color: Colors.grey[600]),
                            const SizedBox(width: 4),
                            Text(distanceText, style: TextStyle(fontSize: 11, color: Colors.grey[600], fontWeight: FontWeight.w500)),
                            const SizedBox(width: 10),
                          ],
                          const Text('LIVE DATA', style: TextStyle(color: Colors.green, fontSize: 10, fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ],
                  ),
                  trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
                  onTap: () => _showDoctorBottomSheet(doctor),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  void _showDoctorBottomSheet(Map<String, dynamic> doctor) {
    _verifiedAddress = null;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) => ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(36)),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: Container(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface.withOpacity(0.9),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(36)),
                border: Border.all(color: Theme.of(context).dividerColor.withOpacity(0.1)),
              ),
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 48, 
                      height: 5, 
                      decoration: BoxDecoration(
                        color: Theme.of(context).dividerColor.withOpacity(0.2), 
                        borderRadius: BorderRadius.circular(10)
                      )
                    )
                  ),
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0.0, end: 1.0),
                        duration: const Duration(milliseconds: 600),
                        curve: Curves.easeOutBack,
                        builder: (context, value, childWidget) => Transform.scale(
                          scale: value,
                          child: Container(
                            height: 64,
                            width: 64,
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.primary.withOpacity(0.1),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Lottie.asset(
                              'assets/lottie/loading.json',
                              fit: BoxFit.contain,
                              errorBuilder: (context, error, stackTrace) => Icon(Iconsax.hospital, color: Theme.of(context).colorScheme.primary, size: 32),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              doctor['name'], 
                              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.5)
                            ),
                            const SizedBox(height: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.secondary.withOpacity(0.1),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                doctor['specialty'] ?? 'Medical Center', 
                                style: TextStyle(color: Theme.of(context).colorScheme.secondary, fontWeight: FontWeight.w600, fontSize: 12)
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 32),
                  _buildDetail(Iconsax.location5, "Location Address", doctor['address'] ?? 'Detecting precise location...'),
                  
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Theme.of(context).dividerColor.withOpacity(0.05),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: _verifiedAddress == null
                      ? TextButton.icon(
                          onPressed: () async {
                            setSheetState(() => _isVerifying = true);
                            final addr = await MapService.reverseGeocode(doctor['lat'], doctor['lng']);
                            setSheetState(() {
                              _verifiedAddress = addr;
                              _isVerifying = false;
                            });
                          },
                          icon: _isVerifying 
                            ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                            : Icon(Iconsax.verify, size: 18, color: Theme.of(context).colorScheme.primary),
                          label: Text(
                            "Verify Live Official Address", 
                            style: TextStyle(fontWeight: FontWeight.w700, color: Theme.of(context).colorScheme.primary)
                          ),
                        )
                      : Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                          child: Row(
                            children: [
                              const Icon(Iconsax.verify5, color: Colors.green, size: 20),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  _verifiedAddress!, 
                                  style: const TextStyle(color: Colors.green, fontWeight: FontWeight.w600, fontSize: 13)
                                ),
                              ),
                            ],
                          ),
                        ),
                  ),

                  const SizedBox(height: 20),
                  
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _openExternalSearch(doctor['name'], doctor['specialty']),
                          icon: const Icon(Iconsax.search_status, size: 18),
                          label: const Text("View on Google Maps"),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                            side: BorderSide(color: Theme.of(context).dividerColor.withOpacity(0.2)),
                          ),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 24),
                  ElevatedButton(
                    onPressed: () {
                      Navigator.pop(context);
                      Navigator.push(context, MaterialPageRoute(builder: (context) => BookAppointmentScreen(doctor: doctor)));
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Theme.of(context).colorScheme.primary,
                      minimumSize: const Size(double.infinity, 64),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                      elevation: 0,
                    ),
                    child: const Text(
                      'Book Consultation', 
                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 17)
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDetail(IconData icon, String label, String value, {Color? color}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: (color ?? Theme.of(context).colorScheme.primary).withOpacity(0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 20, color: color ?? Theme.of(context).colorScheme.primary),
          ),
          const SizedBox(width: 16),
          Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(color: Theme.of(context).colorScheme.onSurface.withOpacity(0.5), fontSize: 12, fontWeight: FontWeight.w500)),
              const SizedBox(height: 2),
              Text(value, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: color ?? Theme.of(context).colorScheme.onSurface)),
            ],
          )),
        ],
      ),
    );
  }

  Widget _buildWelcomeScreen() {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Theme.of(context).colorScheme.primary.withOpacity(0.05),
            Theme.of(context).colorScheme.surface,
          ], 
          begin: Alignment.topCenter, 
          end: Alignment.bottomCenter
        ),
      ),
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            height: 200,
            width: 200,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary.withOpacity(0.1),
              shape: BoxShape.circle,
            ),
            child: Lottie.asset(
              'assets/lottie/loading.json',
              fit: BoxFit.contain,
              errorBuilder: (context, error, stackTrace) => Icon(Iconsax.radar5, size: 80, color: Theme.of(context).colorScheme.primary),
            ),
          ),
          const SizedBox(height: 32),
          Text(
            'Global Medical Explorer', 
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.displaySmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: Theme.of(context).colorScheme.onSurface,
              letterSpacing: -1,
            )
          ),
          const SizedBox(height: 16),
          Text(
            'Discover world-class medical assistance and specialized care anywhere on the planet with real-time GPS tracking.',
            textAlign: TextAlign.center, 
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface.withOpacity(0.6), 
              fontSize: 16,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 60),
          _buildAction('USE CURRENT LOCATION', Iconsax.gps, _useGPSLocation, Theme.of(context).colorScheme.primary),
          const SizedBox(height: 16),
          _buildAction('BROWSE GLOBALLY', Iconsax.global_search, () => setState(() => _userLocation = const LatLng(20.5937, 78.9629)), Colors.transparent, isOutlined: true),
        ],
      ),
    );
  }

  Widget _buildAction(String label, IconData icon, VoidCallback onTap, Color bg, {bool isOutlined = false}) {
    return SizedBox(
      width: double.infinity, 
      height: 60,
      child: ElevatedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, color: isOutlined ? Theme.of(context).colorScheme.primary : Colors.white, size: 20),
        label: Text(label),
        style: ElevatedButton.styleFrom(
          backgroundColor: bg,
          foregroundColor: isOutlined ? Theme.of(context).colorScheme.primary : Colors.white,
          elevation: isOutlined ? 0 : 8,
          shadowColor: bg.withOpacity(0.3),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: isOutlined ? BorderSide(color: Theme.of(context).colorScheme.primary, width: 2) : BorderSide.none,
          ),
        ),
      ),
    );
  }
}

class TrianglePainter extends CustomPainter {
  final Color color;
  TrianglePainter({required this.color});
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final path = ui.Path();
    path.moveTo(0, 0);
    path.lineTo(size.width, 0);
    path.lineTo(size.width / 2, size.height);
    path.close();
    canvas.drawPath(path, paint);
  }
  @override bool shouldRepaint(CustomPainter oldDelegate) => false;
}

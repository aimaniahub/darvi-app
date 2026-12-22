import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/supabase_client_provider.dart';
import '../../domain/entities/vikshha_entities.dart';
import '../../domain/repositories/repositories.dart';

class SupabasePlotRepository implements PlotRepository {
  SupabaseClient get _sb => SupabaseClientProvider.client;

  @override
  Future<List<Project>> getProjects({int workspaceId = 1}) async {
    final rows = await _sb
        .from('projects')
        .select()
        .eq('workspace_id', workspaceId)
        .order('name');
    return rows.map<Project>((r) => Project.fromJson(Map<String, dynamic>.from(r))).toList();
  }

  @override
  Future<Map<String, dynamic>> getProjectSummary(int projectId) async {
    final plots = await _sb
        .from('plots')
        .select('status, total_price, area_sq_ft')
        .eq('project_id', projectId);

    int total = plots.length;
    int available = 0, reserved = 0, booked = 0, sold = 0;
    double totalValue = 0, totalArea = 0;

    for (final p in plots) {
      final st = p['status']?.toString() ?? 'available';
      if (st == 'available') available++;
      if (st == 'reserved') reserved++;
      if (st == 'booked') booked++;
      if (st == 'sold') sold++;
      totalValue += (p['total_price'] as num?)?.toDouble() ?? 0.0;
      totalArea += (p['area_sq_ft'] as num?)?.toDouble() ?? 0.0;
    }

    return {
      'totalPlots': total,
      'availablePlots': available,
      'reservedPlots': reserved,
      'bookedPlots': booked,
      'soldPlots': sold,
      'totalValue': totalValue,
      'totalArea': totalArea,
    };
  }

  @override
  Future<int> saveProject({
    int? id,
    int workspaceId = 1,
    required String name,
    required String code,
    required String location,
    double totalArea = 0.0,
    int totalPlots = 0,
    String? description,
    String? amenities,
    String? legalStatus,
    String? address,
    String? gpsCoordinates,
    String status = 'active',
  }) async {
    final payload = {
      'workspace_id': workspaceId,
      'name': name.trim(),
      'code': code.trim(),
      'location': location.trim(),
      'total_area': totalArea,
      'total_plots': totalPlots,
      'description': description,
      'amenities': amenities,
      'legal_status': legalStatus,
      'address': address,
      'gps_coordinates': gpsCoordinates,
      'status': status,
      'updated_at': DateTime.now().toIso8601String(),
    };
    if (id == null || id == 0) {
      final row = await _sb.from('projects').insert(payload).select('id').single();
      return (row['id'] as num).toInt();
    } else {
      await _sb.from('projects').update(payload).eq('id', id);
      return id;
    }
  }

  @override
  Future<List<Plot>> getPlots({
    int workspaceId = 1,
    int? projectId,
    String? status,
    String? facing,
    double? minPrice,
    double? maxPrice,
    String? query,
  }) async {
    var q = _sb.from('plots').select().eq('workspace_id', workspaceId);
    if (projectId != null) q = q.eq('project_id', projectId);
    if (status != null && status.isNotEmpty && status != 'all') {
      q = q.eq('status', status);
    }
    if (facing != null && facing.isNotEmpty && facing != 'all') {
      q = q.eq('facing', facing);
    }
    if (minPrice != null) q = q.gte('total_price', minPrice);
    if (maxPrice != null) q = q.lte('total_price', maxPrice);
    if (query != null && query.trim().isNotEmpty) {
      final s = query.trim();
      q = q.or('plot_number.ilike.%$s%,unique_plot_id.ilike.%$s%,survey_number.ilike.%$s%');
    }
    final rows = await q.order('plot_number');
    return rows.map<Plot>((r) => Plot.fromJson(Map<String, dynamic>.from(r))).toList();
  }

  @override
  Future<Plot?> getPlotById(int plotId) async {
    final r = await _sb.from('plots').select().eq('id', plotId).maybeSingle();
    return r == null ? null : Plot.fromJson(r);
  }

  @override
  Future<int> savePlot({
    int? id,
    int workspaceId = 1,
    required int projectId,
    required String plotNumber,
    required String uniquePlotId,
    required String dimensions,
    required double areaSqFt,
    String? surveyNumber,
    String? facing,
    double pricePerSqFt = 0.0,
    String status = 'available',
    required double basePrice,
    required double totalPrice,
    String? cropType,
    String? plantationDetails,
    String? imagePath,
    String? documentPath,
    String? notes,
  }) async {
    final payload = {
      'workspace_id': workspaceId,
      'project_id': projectId,
      'plot_number': plotNumber.trim(),
      'unique_plot_id': uniquePlotId.trim(),
      'dimensions': dimensions.trim(),
      'area_sq_ft': areaSqFt,
      'survey_number': surveyNumber,
      'facing': facing,
      'price_per_sq_ft': pricePerSqFt,
      'status': status,
      'base_price': basePrice,
      'total_price': totalPrice,
      'crop_type': cropType,
      'plantation_details': plantationDetails,
      'image_path': imagePath,
      'document_path': documentPath,
      'notes': notes,
      'updated_at': DateTime.now().toIso8601String(),
    };
    if (id == null || id == 0) {
      final row = await _sb.from('plots').insert(payload).select('id').single();
      return (row['id'] as num).toInt();
    } else {
      await _sb.from('plots').update(payload).eq('id', id);
      return id;
    }
  }

  @override
  Future<void> updatePlotStatus(int plotId, String status) async {
    await _sb.from('plots').update({
      'status': status,
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', plotId);
  }

  @override
  Future<void> deletePlot(int plotId) async {
    await _sb.from('plots').delete().eq('id', plotId);
  }

  @override
  Future<List<Map<String, dynamic>>> getPlotHistory(int plotId) async {
    final bookings = await _sb
        .from('plot_bookings')
        .select('id, booking_number, status, total_plot_value, booking_date, customers(name)')
        .eq('plot_id', plotId)
        .order('booking_date', ascending: false);
    return bookings.map((e) => Map<String, dynamic>.from(e)).toList();
  }
}

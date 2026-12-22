DateTime _parseDt(dynamic v, [DateTime? fallback]) {
  if (v == null) return fallback ?? DateTime.now();
  if (v is DateTime) return v;
  return DateTime.tryParse(v.toString()) ?? fallback ?? DateTime.now();
}

DateTime? _parseDtNullable(dynamic v) {
  if (v == null) return null;
  if (v is DateTime) return v;
  return DateTime.tryParse(v.toString());
}

class Project {
  const Project({
    required this.id,
    this.workspaceId = 1,
    required this.name,
    required this.code,
    this.location = '',
    this.totalArea = 0.0,
    this.totalPlots = 0,
    this.description,
    this.amenities,
    this.legalStatus,
    this.address,
    this.gpsCoordinates,
    this.status = 'active',
    required this.createdAt,
  });

  final int id;
  final int workspaceId;
  final String name;
  final String code;
  final String location;
  final double totalArea;
  final int totalPlots;
  final String? description;
  final String? amenities;
  final String? legalStatus;
  final String? address;
  final String? gpsCoordinates;
  final String status;
  final DateTime createdAt;

  factory Project.fromJson(Map<String, dynamic> j) => Project(
        id: (j['id'] as num).toInt(),
        workspaceId: (j['workspace_id'] as num?)?.toInt() ?? 1,
        name: j['name']?.toString() ?? '',
        code: j['code']?.toString() ?? '',
        location: j['location']?.toString() ?? '',
        totalArea: (j['total_area'] as num?)?.toDouble() ?? 0.0,
        totalPlots: (j['total_plots'] as num?)?.toInt() ?? 0,
        description: j['description']?.toString(),
        amenities: j['amenities']?.toString(),
        legalStatus: j['legal_status']?.toString(),
        address: j['address']?.toString(),
        gpsCoordinates: j['gps_coordinates']?.toString(),
        status: j['status']?.toString() ?? 'active',
        createdAt: _parseDt(j['created_at']),
      );
}

class Plot {
  const Plot({
    required this.id,
    this.workspaceId = 1,
    required this.projectId,
    required this.plotNumber,
    required this.uniquePlotId,
    this.dimensions = '',
    this.areaSqFt = 0.0,
    this.surveyNumber,
    this.facing,
    this.pricePerSqFt = 0.0,
    this.status = 'available',
    this.basePrice = 0.0,
    this.totalPrice = 0.0,
    this.cropType,
    this.plantationDetails,
    this.imagePath,
    this.documentPath,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
  });

  final int id;
  final int workspaceId;
  final int projectId;
  final String plotNumber;
  final String uniquePlotId;
  final String dimensions;
  final double areaSqFt;
  final String? surveyNumber;
  final String? facing;
  final double pricePerSqFt;
  final String status;
  final double basePrice;
  final double totalPrice;
  final String? cropType;
  final String? plantationDetails;
  final String? imagePath;
  final String? documentPath;
  final String? notes;
  final DateTime createdAt;

  DateTime get quotationDate => createdAt;
  final DateTime updatedAt;

  factory Plot.fromJson(Map<String, dynamic> j) => Plot(
        id: (j['id'] as num).toInt(),
        workspaceId: (j['workspace_id'] as num?)?.toInt() ?? 1,
        projectId: (j['project_id'] as num).toInt(),
        plotNumber: j['plot_number']?.toString() ?? '',
        uniquePlotId: j['unique_plot_id']?.toString() ?? '',
        dimensions: j['dimensions']?.toString() ?? '',
        areaSqFt: (j['area_sq_ft'] as num?)?.toDouble() ?? 0.0,
        surveyNumber: j['survey_number']?.toString(),
        facing: j['facing']?.toString(),
        pricePerSqFt: (j['price_per_sq_ft'] as num?)?.toDouble() ?? 0.0,
        status: j['status']?.toString() ?? 'available',
        basePrice: (j['base_price'] as num?)?.toDouble() ?? 0.0,
        totalPrice: (j['total_price'] as num?)?.toDouble() ?? 0.0,
        cropType: j['crop_type']?.toString(),
        plantationDetails: j['plantation_details']?.toString(),
        imagePath: j['image_path']?.toString(),
        documentPath: j['document_path']?.toString(),
        notes: j['notes']?.toString(),
        createdAt: _parseDt(j['created_at']),
        updatedAt: _parseDt(j['updated_at']),
      );
}

class Lead {
  const Lead({
    required this.id,
    this.workspaceId = 1,
    required this.name,
    required this.phone,
    this.alternatePhone,
    this.email,
    this.address,
    this.city,
    this.district,
    this.source = 'Walk-in',
    this.priority = 'medium',
    this.interestedProjectId,
    this.interestedPlotId,
    this.interestedPlotSize,
    this.budget = 0.0,
    this.requirements,
    this.stage = 'new',
    this.assignedEmployeeId,
    this.nextFollowUpDate,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
  });

  final int id;
  final int workspaceId;
  final String name;
  final String phone;
  final String? alternatePhone;
  final String? email;
  final String? address;
  final String? city;
  final String? district;
  final String source;
  final String priority;
  final int? interestedProjectId;
  final int? interestedPlotId;
  final String? interestedPlotSize;
  final double budget;
  final String? requirements;
  final String stage;
  final int? assignedEmployeeId;
  final DateTime? nextFollowUpDate;
  final String? notes;
  final DateTime createdAt;

  DateTime get quotationDate => createdAt;
  final DateTime updatedAt;

  factory Lead.fromJson(Map<String, dynamic> j) => Lead(
        id: (j['id'] as num).toInt(),
        workspaceId: (j['workspace_id'] as num?)?.toInt() ?? 1,
        name: j['name']?.toString() ?? '',
        phone: j['phone']?.toString() ?? '',
        alternatePhone: j['alternate_phone']?.toString(),
        email: j['email']?.toString(),
        address: j['address']?.toString(),
        city: j['city']?.toString(),
        district: j['district']?.toString(),
        source: j['source']?.toString() ?? 'Walk-in',
        priority: j['priority']?.toString() ?? 'medium',
        interestedProjectId: (j['interested_project_id'] as num?)?.toInt(),
        interestedPlotId: (j['interested_plot_id'] as num?)?.toInt(),
        interestedPlotSize: j['interested_plot_size']?.toString(),
        budget: (j['budget'] as num?)?.toDouble() ?? 0.0,
        requirements: j['requirements']?.toString(),
        stage: (j['status'] ?? j['stage'])?.toString() ?? 'new',
        assignedEmployeeId: (j['assigned_employee_id'] as num?)?.toInt(),
        nextFollowUpDate: _parseDtNullable(j['next_follow_up'] ?? j['next_follow_up_date']),
        notes: j['notes']?.toString(),
        createdAt: _parseDt(j['created_at']),
        updatedAt: _parseDt(j['updated_at']),
      );
}

class SiteVisit {
  const SiteVisit({
    required this.id,
    this.workspaceId = 1,
    required this.leadId,
    this.projectId,
    this.plotId,
    required this.scheduledDate,
    this.conductedByEmployeeId,
    this.feedback,
    this.status = 'scheduled',
    required this.createdAt,
  });

  final int id;
  final int workspaceId;
  final int leadId;
  final int? projectId;
  final int? plotId;
  final DateTime scheduledDate;
  final int? conductedByEmployeeId;
  final String? feedback;
  final String status;
  final DateTime createdAt;

  factory SiteVisit.fromJson(Map<String, dynamic> j) => SiteVisit(
        id: (j['id'] as num).toInt(),
        workspaceId: (j['workspace_id'] as num?)?.toInt() ?? 1,
        leadId: (j['lead_id'] as num).toInt(),
        projectId: (j['project_id'] as num?)?.toInt(),
        plotId: (j['plot_id'] as num?)?.toInt(),
        scheduledDate: _parseDt(j['visit_date'] ?? j['scheduled_date']),
        conductedByEmployeeId: (j['employee_id'] ?? j['conducted_by_employee_id']) as int?,
        feedback: j['feedback']?.toString(),
        status: j['status']?.toString() ?? 'scheduled',
        createdAt: _parseDt(j['created_at']),
      );
}

class LeadActivity {
  const LeadActivity({
    required this.id,
    this.workspaceId = 1,
    required this.leadId,
    this.employeeId,
    required this.activityType,
    required this.notes,
    required this.createdAt,
  });

  final int id;
  final int workspaceId;
  final int leadId;
  final int? employeeId;
  final String activityType;
  final String notes;
  final DateTime createdAt;

  factory LeadActivity.fromJson(Map<String, dynamic> j) => LeadActivity(
        id: (j['id'] as num).toInt(),
        workspaceId: (j['workspace_id'] as num?)?.toInt() ?? 1,
        leadId: (j['lead_id'] as num).toInt(),
        employeeId: (j['employee_id'] as num?)?.toInt(),
        activityType: j['activity_type']?.toString() ?? '',
        notes: j['notes']?.toString() ?? '',
        createdAt: _parseDt(j['created_at']),
      );
}

class Quotation {
  const Quotation({
    required this.id,
    this.workspaceId = 1,
    required this.quotationNumber,
    this.customerId,
    this.leadId,
    this.plotId,
    this.customerName = '',
    this.customerPhone = '',
    required this.validUntil,
    this.subtotal = 0.0,
    this.discountTotal = 0.0,
    this.taxTotal = 0.0,
    this.cgstTotal = 0.0,
    this.sgstTotal = 0.0,
    this.igstTotal = 0.0,
    this.totalAmount = 0.0,
    this.status = 'draft',
    this.terms,
    this.notes,
    required this.createdAt,
  });

  final int id;
  final int workspaceId;
  final String quotationNumber;
  final int? customerId;
  final int? leadId;
  final int? plotId;
  final String customerName;
  final String customerPhone;
  final DateTime validUntil;
  final double subtotal;
  final double discountTotal;
  final double taxTotal;
  final double cgstTotal;
  final double sgstTotal;
  final double igstTotal;
  final double totalAmount;
  final String status;
  final String? terms;
  final String? notes;
  final DateTime createdAt;

  DateTime get quotationDate => createdAt;

  factory Quotation.fromJson(Map<String, dynamic> j) => Quotation(
        id: (j['id'] as num).toInt(),
        workspaceId: (j['workspace_id'] as num?)?.toInt() ?? 1,
        quotationNumber: (j['quotation_no'] ?? j['quotation_number'])?.toString() ?? '',
        customerId: (j['customer_id'] as num?)?.toInt(),
        leadId: (j['lead_id'] as num?)?.toInt(),
        plotId: (j['plot_id'] as num?)?.toInt(),
        customerName: j['customer_name']?.toString() ?? '',
        customerPhone: j['customer_phone']?.toString() ?? '',
        validUntil: _parseDt(j['valid_until']),
        subtotal: (j['subtotal'] as num?)?.toDouble() ?? 0.0,
        discountTotal: (j['discount_total'] as num?)?.toDouble() ?? 0.0,
        taxTotal: (j['tax_total'] as num?)?.toDouble() ?? 0.0,
        cgstTotal: (j['cgst_total'] as num?)?.toDouble() ?? 0.0,
        sgstTotal: (j['sgst_total'] as num?)?.toDouble() ?? 0.0,
        igstTotal: (j['igst_total'] as num?)?.toDouble() ?? 0.0,
        totalAmount: (j['total'] ?? j['total_amount'] as num?)?.toDouble() ?? 0.0,
        status: j['status']?.toString() ?? 'draft',
        terms: j['terms']?.toString(),
        notes: j['notes']?.toString(),
        createdAt: _parseDt(j['created_at']),
      );
}

class QuotationItem {
  const QuotationItem({
    required this.id,
    required this.quotationId,
    this.productId,
    required this.description,
    required this.qty,
    required this.unitPrice,
    this.discount = 0.0,
    this.taxRate = 0.0,
    required this.lineTotal,
  });

  final int id;
  final int quotationId;
  final int? productId;
  final String description;
  final int qty;
  final double unitPrice;
  final double discount;
  final double taxRate;
  final double lineTotal;

  String get itemName => description;
  double get price => unitPrice;
  String get itemType => productId != null ? 'product' : 'plot';
  int get quantity => qty;
  double get gstRate => taxRate;
  double get total => lineTotal;

  factory QuotationItem.fromJson(Map<String, dynamic> j) => QuotationItem(
        id: (j['id'] as num).toInt(),
        quotationId: (j['quotation_id'] as num).toInt(),
        productId: (j['product_id'] as num?)?.toInt(),
        description: j['description']?.toString() ?? '',
        qty: (j['qty'] as num?)?.toInt() ?? 1,
        unitPrice: (j['unit_price'] as num?)?.toDouble() ?? 0.0,
        discount: (j['discount'] as num?)?.toDouble() ?? 0.0,
        taxRate: (j['tax_rate'] as num?)?.toDouble() ?? 0.0,
        lineTotal: (j['line_total'] as num?)?.toDouble() ?? 0.0,
      );
}

class PlotBooking {
  const PlotBooking({
    required this.id,
    this.workspaceId = 1,
    required this.bookingNumber,
    required this.plotId,
    this.customerId,
    this.leadId,
    this.employeeId,
    this.totalPlotValue = 0.0,
    this.bookingAmount = 0.0,
    this.paidAmount = 0.0,
    this.status = 'active',
    this.agreementStatus = 'pending',
    required this.bookingDate,
    this.notes,
    this.cancellationReason,
    this.refundAmount = 0.0,
  });

  final int id;
  final int workspaceId;
  final String bookingNumber;
  final int plotId;
  final int? customerId;
  final int? leadId;
  final int? employeeId;
  final double totalPlotValue;
  final double bookingAmount;
  final double paidAmount;
  final String status;
  final String agreementStatus;
  final DateTime bookingDate;
  final String? notes;
  final String? cancellationReason;
  final double refundAmount;

  PlotBooking copyWith({
    String? cancellationReason,
    double? refundAmount,
  }) =>
      this;

  factory PlotBooking.fromJson(Map<String, dynamic> j) => PlotBooking(
        id: (j['id'] as num).toInt(),
        workspaceId: (j['workspace_id'] as num?)?.toInt() ?? 1,
        bookingNumber: (j['booking_no'] ?? j['booking_number'])?.toString() ?? '',
        plotId: (j['plot_id'] as num).toInt(),
        customerId: (j['customer_id'] as num?)?.toInt(),
        leadId: (j['lead_id'] as num?)?.toInt(),
        employeeId: (j['employee_id'] as num?)?.toInt(),
        totalPlotValue: (j['total_amount'] ?? j['total_plot_value'] as num?)?.toDouble() ?? 0.0,
        bookingAmount: (j['token_amount'] ?? j['booking_amount'] as num?)?.toDouble() ?? 0.0,
        paidAmount: (j['paid_amount'] as num?)?.toDouble() ?? 0.0,
        status: j['status']?.toString() ?? 'active',
        agreementStatus: j['agreement_status']?.toString() ?? 'pending',
        bookingDate: _parseDt(j['booking_date']),
        notes: j['notes']?.toString(),
        cancellationReason: j['cancellation_reason']?.toString() ?? j['notes']?.toString(),
        refundAmount: (j['refund_amount'] as num?)?.toDouble() ?? 0.0,
      );
}

class BookingInstallment {
  const BookingInstallment({
    required this.id,
    required this.bookingId,
    required this.installmentNumber,
    required this.dueDate,
    this.amount = 0.0,
    this.paidAmount = 0.0,
    this.status = 'pending',
    this.paidDate,
  });

  final int id;
  final int bookingId;
  final int installmentNumber;
  final DateTime dueDate;
  final double amount;
  final double paidAmount;
  final String status;
  final DateTime? paidDate;

  String get title => 'Installment #$installmentNumber';

  factory BookingInstallment.fromJson(Map<String, dynamic> j) => BookingInstallment(
        id: (j['id'] as num).toInt(),
        bookingId: (j['booking_id'] as num).toInt(),
        installmentNumber: (j['installment_no'] ?? j['installment_number'] as num?)?.toInt() ?? 1,
        dueDate: _parseDt(j['due_date']),
        amount: (j['amount'] as num?)?.toDouble() ?? 0.0,
        paidAmount: (j['paid_amount'] as num?)?.toDouble() ?? 0.0,
        status: j['status']?.toString() ?? 'pending',
        paidDate: _parseDtNullable(j['paid_at'] ?? j['paid_date']),
      );
}

class DeliveryOrder {
  const DeliveryOrder({
    required this.id,
    this.workspaceId = 1,
    required this.deliveryNumber,
    this.saleId,
    this.customerId,
    this.employeeId,
    this.deliveryAddress = '',
    this.transporterName,
    this.vehicleNumber,
    this.trackingNumber,
    this.shippingCharges = 0.0,
    this.status = 'pending',
    this.dispatchDate,
    this.expectedDeliveryDate,
    this.deliveredDate,
    this.proofOfDelivery,
    this.notes,
    required this.createdAt,
  });

  final int id;
  final int workspaceId;
  final String deliveryNumber;
  final int? saleId;
  final int? customerId;
  final int? employeeId;
  final String deliveryAddress;
  final String? transporterName;
  final String? vehicleNumber;
  final String? trackingNumber;
  final double shippingCharges;
  final String status;
  final DateTime? dispatchDate;
  final DateTime? expectedDeliveryDate;
  final DateTime? deliveredDate;
  final String? proofOfDelivery;
  final String? notes;
  final DateTime createdAt;

  DateTime get quotationDate => createdAt;

  factory DeliveryOrder.fromJson(Map<String, dynamic> j) => DeliveryOrder(
        id: (j['id'] as num).toInt(),
        workspaceId: (j['workspace_id'] as num?)?.toInt() ?? 1,
        deliveryNumber: (j['delivery_no'] ?? j['delivery_number'])?.toString() ?? '',
        saleId: (j['sale_id'] as num?)?.toInt(),
        customerId: (j['customer_id'] as num?)?.toInt(),
        employeeId: (j['employee_id'] as num?)?.toInt(),
        deliveryAddress: j['delivery_address']?.toString() ?? '',
        transporterName: (j['driver_name'] ?? j['transporter_name'])?.toString(),
        vehicleNumber: (j['vehicle_no'] ?? j['vehicle_number'])?.toString(),
        trackingNumber: j['tracking_number']?.toString(),
        shippingCharges: (j['shipping_charges'] as num?)?.toDouble() ?? 0.0,
        status: j['status']?.toString() ?? 'pending',
        dispatchDate: _parseDtNullable(j['dispatch_date']),
        expectedDeliveryDate: _parseDtNullable(j['scheduled_date'] ?? j['expected_delivery_date']),
        deliveredDate: _parseDtNullable(j['delivered_at'] ?? j['delivered_date']),
        proofOfDelivery: j['proof_of_delivery']?.toString(),
        notes: j['notes']?.toString(),
        createdAt: _parseDt(j['created_at']),
      );
}

class DeliveryOrderItem {
  const DeliveryOrderItem({
    required this.id,
    required this.deliveryOrderId,
    this.productId,
    required this.productName,
    required this.qty,
    this.unit = 'Unit',
  });

  final int id;
  final int deliveryOrderId;
  final int? productId;
  final String productName;
  final int qty;
  final String unit;

  int get quantity => qty;

  factory DeliveryOrderItem.fromJson(Map<String, dynamic> j) => DeliveryOrderItem(
        id: (j['id'] as num).toInt(),
        deliveryOrderId: (j['delivery_order_id'] as num).toInt(),
        productId: (j['product_id'] as num?)?.toInt(),
        productName: j['product_name']?.toString() ?? '',
        qty: (j['qty'] as num?)?.toInt() ?? 1,
        unit: j['unit']?.toString() ?? 'Unit',
      );
}

class Sale {
  const Sale({
    required this.id,
    this.workspaceId = 1,
    required this.invoiceNo,
    this.customerId,
    this.employeeId,
    this.cashierName,
    this.customerName,
    this.customerPhone,
    this.customerAddress,
    this.subtotal = 0.0,
    this.discountTotal = 0.0,
    this.taxTotal = 0.0,
    this.cgstTotal = 0.0,
    this.sgstTotal = 0.0,
    this.igstTotal = 0.0,
    this.roundOff = 0.0,
    this.total = 0.0,
    this.paid = 0.0,
    this.changeAmount = 0.0,
    this.paymentMethod = 'cash',
    this.status = 'completed',
    this.notes,
    this.receiptText,
    required this.createdAt,
  });

  final int id;
  final int workspaceId;
  final String invoiceNo;
  final int? customerId;
  final int? employeeId;
  final String? cashierName;
  final String? customerName;
  final String? customerPhone;
  final String? customerAddress;
  final double subtotal;
  final double discountTotal;
  final double taxTotal;
  final double cgstTotal;
  final double sgstTotal;
  final double igstTotal;
  final double roundOff;
  final double total;
  final double paid;
  final double changeAmount;
  final String paymentMethod;
  final String status;
  final String? notes;
  final String? receiptText;
  final DateTime createdAt;

  factory Sale.fromJson(Map<String, dynamic> j) => Sale(
        id: (j['id'] as num).toInt(),
        workspaceId: (j['workspace_id'] as num?)?.toInt() ?? 1,
        invoiceNo: j['invoice_no']?.toString() ?? '',
        customerId: (j['customer_id'] as num?)?.toInt(),
        employeeId: (j['employee_id'] as num?)?.toInt(),
        cashierName: j['cashier_name']?.toString(),
        customerName: j['customer_name']?.toString(),
        customerPhone: j['customer_phone']?.toString(),
        customerAddress: j['customer_address']?.toString(),
        subtotal: (j['subtotal'] as num?)?.toDouble() ?? 0.0,
        discountTotal: (j['discount_total'] as num?)?.toDouble() ?? 0.0,
        taxTotal: (j['tax_total'] as num?)?.toDouble() ?? 0.0,
        cgstTotal: (j['cgst_total'] as num?)?.toDouble() ?? 0.0,
        sgstTotal: (j['sgst_total'] as num?)?.toDouble() ?? 0.0,
        igstTotal: (j['igst_total'] as num?)?.toDouble() ?? 0.0,
        roundOff: (j['round_off'] as num?)?.toDouble() ?? 0.0,
        total: (j['total'] as num?)?.toDouble() ?? 0.0,
        paid: (j['paid'] as num?)?.toDouble() ?? 0.0,
        changeAmount: (j['change_amount'] as num?)?.toDouble() ?? 0.0,
        paymentMethod: j['payment_method']?.toString() ?? 'cash',
        status: j['status']?.toString() ?? 'completed',
        notes: j['notes']?.toString(),
        receiptText: j['receipt_text']?.toString(),
        createdAt: _parseDt(j['created_at']),
      );
}

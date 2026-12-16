import 'package:drift/drift.dart';

import '../../../core/models/app_models.dart';
import '../../local/db/app_database.dart';

/// Corporate identity constants for Darvi Group Agri Tech
class DarviCorporateInfo {
  static const int primaryWorkspaceId = 1;
  static const String businessName = 'Darvi Group Agri Tech';
  static const String gstin = '29BKZPA0053M1ZQ';
  static const String address = '#2 Totad Building, Arjun Vihar, Gokul Road, Hubli, Karnataka 580030';
  static const String phone = '9986890777';
  static const String stateCode = '29';
  static const String currency = 'INR';
  static const String receiptSlogan = 'Improving Agriculture, Improving lives.';
  static const String receiptTerms = 'Goods once sold will not be taken back or exchanged.\nNo cash payments accepted.';
}

/// Product SKU to image map (Darvi Nursery Plant Catalog)
const _productImageUrls = <String, String>{
  'PLT-TMB-001': 'https://images.unsplash.com/photo-1542601906990-b4d3fb778b09?w=300&h=300&fit=crop',
  'PLT-TMB-002': 'https://images.unsplash.com/photo-1518531933037-91b2f5f229cc?w=300&h=300&fit=crop',
  'PLT-TMB-003': 'https://images.unsplash.com/photo-1502082553048-f009c37129b9?w=300&h=300&fit=crop',
  'PLT-TMB-004': 'https://images.unsplash.com/photo-1441974231531-c6227db76b6e?w=300&h=300&fit=crop',
  'PLT-FRT-001': 'https://images.unsplash.com/photo-1553279768-865429fa0078?w=300&h=300&fit=crop',
  'PLT-FRT-002': 'https://images.unsplash.com/photo-1536511132770-e5058c7e8c46?w=300&h=300&fit=crop',
  'PLT-FRT-003': 'https://images.unsplash.com/photo-1571771894821-ce9b6c11b08e?w=300&h=300&fit=crop',
  'PLT-FRT-004': 'https://images.unsplash.com/photo-1590502593747-42a996133562?w=300&h=300&fit=crop',
  'PLT-ORN-001': 'https://images.unsplash.com/photo-1614594975525-e45190c55d0b?w=300&h=300&fit=crop',
  'PLT-ORN-002': 'https://images.unsplash.com/photo-1614594805320-e6a5549d7f95?w=300&h=300&fit=crop',
  'PLT-ORN-003': 'https://images.unsplash.com/photo-1593482892290-f54927ae1bb6?w=300&h=300&fit=crop',
  'PLT-ORN-004': 'https://images.unsplash.com/photo-1545241047-6083a3684587?w=300&h=300&fit=crop',
  'PLT-FRZ-001': 'https://images.unsplash.com/photo-1416879595882-3373a0480b5b?w=300&h=300&fit=crop',
  'PLT-FRZ-002': 'https://images.unsplash.com/photo-1464226184884-fa280b87c399?w=300&h=300&fit=crop',
  'PLT-FRZ-003': 'https://images.unsplash.com/photo-1523348837708-15d4a09cfac2?w=300&h=300&fit=crop',
  'PLT-FRZ-004': 'https://images.unsplash.com/photo-1585320806297-9794b3e4eeae?w=300&h=300&fit=crop',
  'PLT-SED-001': 'https://images.unsplash.com/photo-1490750967868-88aa4486c946?w=300&h=300&fit=crop',
  'PLT-POT-001': 'https://images.unsplash.com/photo-1558904541-efa843a96f01?w=300&h=300&fit=crop',
  'PLT-POT-002': 'https://images.unsplash.com/photo-1485955900006-10f4d324d411?w=300&h=300&fit=crop',
  'PLT-POT-003': 'https://images.unsplash.com/photo-1466692476868-aef1dfb1e735?w=300&h=300&fit=crop',
};

class SeedData {
  const SeedData(this.db);

  final AppDatabase db;

  Future<void> ensureSeeded() async {
    // 0. Ensure schema tables and auto-heal any legacy text date values before reading tables
    await db.ensureGroup1SchemaTables();
    await db.ensureGroup2SchemaTables();
    await db.ensureGroup3SchemaTables();
    await db.ensureGroup4SchemaTables();
    await db.ensurePhase4_4SchemaTables();
    await db.sanitizeDateTimeColumns();

    // 1. Ensure primary Darvi workspace exists
    await _ensurePrimaryWorkspace();

    // 2. Ensure Darvi default financial accounts exist (Cash, Bank, UPI)
    await _ensureDefaultAccounts();

    // 3. Ensure Darvi corporate app settings
    await _ensureSettings();

    // 4. Ensure default shift templates & role employees
    await _ensureDefaultEmployees();

    // 5. Ensure Admin user for darvigroup@gmail.com
    await _ensureDefaultUsers();

    // 6. Seed Plant & Nursery Categories & Products (and remove any dummy grocery items)
    await _seedCategoriesAndProducts();

    // 7. Seed system default Walk-in Customer (no dummy CRM/leads/follow-ups)
    await _seedCustomersSuppliers();

    // 7b. Ensure Karnataka & National Public Holidays (2026-2027) exist offline
    await _ensurePublicHolidays();

    // 8. Clean up any legacy seeded dummy CRM / bell-icon records
    await _cleanupDummyCrmAndBellData();
  }

  Future<void> _ensurePublicHolidays() async {
    try {
      final countRows = await db.customSelect('SELECT COUNT(*) AS cnt FROM holidays WHERE workspace_id = 1').get();
      final count = (countRows.first.data['cnt'] as num?)?.toInt() ?? 0;
      if (count > 0) return;

      const defaults = <(String, String, bool)>[
        ('2026-01-15', 'Makara Sankranti', false),
        ('2026-01-26', 'Republic Day', false),
        ('2026-03-04', 'Holi', true),
        ('2026-03-19', 'Ugadi Festival', false),
        ('2026-03-21', 'Id-ul-Fitr (Ramzan)', false),
        ('2026-03-31', 'Mahaveera Jayanthi', false),
        ('2026-04-03', 'Good Friday', false),
        ('2026-04-14', 'Dr. B.R. Ambedkar Jayanthi', false),
        ('2026-05-01', 'May Day (Labour Day)', false),
        ('2026-05-28', 'Bakrid (Eid al-Adha)', false),
        ('2026-06-26', 'Last Day of Moharam', false),
        ('2026-08-15', 'Independence Day', false),
        ('2026-08-21', 'Varamahalakshmi Vrata', false),
        ('2026-08-26', 'Eid-Milad', false),
        ('2026-09-04', 'Sri Krishna Janmashtami', false),
        ('2026-09-14', 'Ganesh Chaturthi', false),
        ('2026-10-02', 'Mahatma Gandhi Jayanthi', false),
        ('2026-10-10', 'Mahalaya Amavasye', false),
        ('2026-10-20', 'Ayudha Puja / Mahanavami', false),
        ('2026-10-21', 'Vijayadashami (Dussehra)', false),
        ('2026-10-26', 'Maharishi Valmiki Jayanthi', false),
        ('2026-11-01', 'Karnataka Rajyotsava', false),
        ('2026-11-10', 'Deepavali (Diwali)', false),
        ('2026-11-27', 'Kanakadasa Jayanthi', false),
        ('2026-12-25', 'Christmas Day', false),
        ('2027-01-15', 'Makara Sankranti', false),
        ('2027-01-26', 'Republic Day', false),
        ('2027-03-06', 'Maha Shivaratri', false),
        ('2027-03-10', 'Id-ul-Fitr (Ramzan)', false),
        ('2027-03-23', 'Holi', true),
        ('2027-03-26', 'Good Friday', false),
        ('2027-04-07', 'Ugadi Festival', false),
        ('2027-04-14', 'Dr. B.R. Ambedkar Jayanthi', false),
        ('2027-05-01', 'May Day (Labour Day)', false),
        ('2027-05-17', 'Bakrid (Eid al-Adha)', false),
        ('2027-06-16', 'Last Day of Moharam', false),
        ('2027-08-15', 'Independence Day', false),
        ('2027-09-04', 'Ganesh Chaturthi', false),
        ('2027-09-29', 'Mahalaya Amavasye', false),
        ('2027-10-02', 'Mahatma Gandhi Jayanthi', false),
        ('2027-10-09', 'Dussehra (Vijaya Dashmi)', false),
        ('2027-10-15', 'Valmiki Jayanthi', false),
        ('2027-10-28', 'Naraka Chaturdashi', false),
        ('2027-10-29', 'Deepavali (Diwali)', false),
        ('2027-10-30', 'Balipadyami / Deepavali', false),
        ('2027-11-01', 'Karnataka Rajyotsava', false),
        ('2027-11-16', 'Kanakadasa Jayanthi', false),
        ('2027-12-25', 'Christmas Day', false),
      ];
      final nowSeconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      for (final h in defaults) {
        await db.customStatement(
          'INSERT INTO holidays (workspace_id, name, date, is_optional, created_at) VALUES (1, ?, ?, ?, ?)',
          [h.$2, h.$1, h.$3 ? 1 : 0, nowSeconds],
        );
      }
    } catch (_) {}
  }

  Future<void> _cleanupDummyCrmAndBellData() async {
    try {
      await db.customStatement(
        "DELETE FROM crm_follow_ups WHERE remarks = 'Confirm weekend site visit logistics and vehicle pickup'",
      );
      await db.customStatement(
        "DELETE FROM site_visits WHERE feedback = 'Customer interested in soil health report and boundary fencing.'",
      );
      await db.customStatement(
        "DELETE FROM leads WHERE phone IN ('9845112233', '9448223344') AND name IN ('Ramesh Kulkarni', 'Ananya Patil')",
      );
      await db.customStatement(
        "DELETE FROM quotations WHERE quotation_number = 'QT-2026-0001' AND customer_name = 'Ramesh Kulkarni'",
      );
      await db.customStatement(
        "DELETE FROM plot_bookings WHERE booking_number = 'BK-2026-0001'",
      );
    } catch (_) {}
  }

  Future<void> _ensurePrimaryWorkspace() async {
    await db.into(db.workspaces).insert(
          WorkspacesCompanion.insert(
            id: const Value(1),
            businessName: DarviCorporateInfo.businessName,
            gstin: const Value(DarviCorporateInfo.gstin),
            address: const Value(DarviCorporateInfo.address),
            phone: const Value(DarviCorporateInfo.phone),
            receiptSlogan: const Value(DarviCorporateInfo.receiptSlogan),
            receiptTerms: const Value(DarviCorporateInfo.receiptTerms),
            currency: const Value(DarviCorporateInfo.currency),
            isDefault: const Value(true),
          ),
          mode: InsertMode.insertOrIgnore,
        );
    await db.into(db.workspaces).insert(
          const WorkspacesCompanion(
            id: Value(2),
            businessName: Value('Darvi Agro Dharwad Branch'),
            gstin: Value('29AABBD1234F1Z9'),
            address: Value('PB Road, Dharwad, Karnataka 580001'),
            phone: Value('+91 836 244 5566'),
            currency: Value('INR'),
            isDefault: Value(false),
          ),
          mode: InsertMode.insertOrIgnore,
        );
  }

  Future<void> _ensureDefaultAccounts() async {
    await db.into(db.accounts).insert(
          const AccountsCompanion(
            id: Value(1),
            workspaceId: Value(1),
            name: Value('Store Cash Drawer'),
            type: Value('cash'),
            isDefault: Value(false),
          ),
          mode: InsertMode.insertOrIgnore,
        );
    await db.into(db.accounts).insert(
          const AccountsCompanion(
            id: Value(2),
            workspaceId: Value(1),
            name: Value('Company Bank Account'),
            type: Value('bank'),
            isDefault: Value(false),
          ),
          mode: InsertMode.insertOrIgnore,
        );
    await db.into(db.accounts).insert(
          const AccountsCompanion(
            id: Value(3),
            workspaceId: Value(1),
            name: Value('Store UPI Account'),
            type: Value('upi'),
            isDefault: Value(true),
          ),
          mode: InsertMode.insertOrIgnore,
        );

    // Workspace 2 Accounts
    await db.into(db.accounts).insert(
          const AccountsCompanion(
            id: Value(4),
            workspaceId: Value(2),
            name: Value('Dharwad Branch Cash Drawer'),
            type: Value('cash'),
            isDefault: Value(false),
          ),
          mode: InsertMode.insertOrIgnore,
        );
    await db.into(db.accounts).insert(
          const AccountsCompanion(
            id: Value(5),
            workspaceId: Value(2),
            name: Value('Dharwad Branch Bank Account'),
            type: Value('bank'),
            isDefault: Value(false),
          ),
          mode: InsertMode.insertOrIgnore,
        );
  }

  Future<void> _ensureDefaultEmployees() async {
    final nowSeconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final existingShifts = await db.customSelect('SELECT COUNT(*) as count FROM shifts').getSingle();
    if ((existingShifts.data['count'] as num) == 0) {
      await db.customStatement('''
        INSERT INTO shifts (id, workspace_id, name, start_time, end_time, break_minutes, grace_minutes, is_overnight, is_active, created_at)
        VALUES (1, 1, 'General Day Shift', '09:00', '18:00', 30, 15, 0, 1, ?)
      ''', [nowSeconds]);
      await db.customStatement('''
        INSERT INTO shifts (id, workspace_id, name, start_time, end_time, break_minutes, grace_minutes, is_overnight, is_active, created_at)
        VALUES (2, 1, 'Morning Shift', '07:00', '15:30', 30, 15, 0, 1, ?)
      ''', [nowSeconds]);
      await db.customStatement('''
        INSERT INTO shifts (id, workspace_id, name, start_time, end_time, break_minutes, grace_minutes, is_overnight, is_active, created_at)
        VALUES (3, 1, 'Evening Shift', '14:00', '22:30', 30, 15, 0, 1, ?)
      ''', [nowSeconds]);
    }

    // Normalize any legacy complex roles to Nursery Employee ('cashier') and keep only 2 active Nursery Employees
    await db.customStatement(
      "UPDATE employees SET role = 'cashier', designation = 'Nursery Employee' WHERE role <> 'admin'",
    );
    await db.customStatement(
      "DELETE FROM employees WHERE employee_code IN ('FLD001', 'AGR001')",
    );

    final existingEmployees = await db.select(db.employees).get();
    if (existingEmployees.isEmpty) {
      await db.batch((batch) {
        batch.insertAll(db.employees, [
          EmployeesCompanion.insert(
            workspaceId: DarviCorporateInfo.primaryWorkspaceId,
            employeeCode: 'ADMIN001',
            name: 'Darvi Administrator',
            phone: '9986890777',
            email: const Value('darvigroup@gmail.com'),
            role: 'admin',
            designation: 'Administrator',
            department: const Value('Management'),
            loginPin: '9988',
            baseSalary: const Value(50000.0),
            isActive: const Value(true),
          ),
          EmployeesCompanion.insert(
            workspaceId: DarviCorporateInfo.primaryWorkspaceId,
            employeeCode: 'CSH001',
            name: 'Ananya Deshpande',
            phone: '9845223344',
            email: const Value('ananya@darvigroup.in'),
            role: 'cashier',
            designation: 'Nursery Employee',
            department: const Value('Nursery'),
            loginPin: '1234',
            baseSalary: const Value(18000.0),
            isActive: const Value(true),
          ),
          EmployeesCompanion.insert(
            workspaceId: DarviCorporateInfo.primaryWorkspaceId,
            employeeCode: 'MGR001',
            name: 'Raghavendra Kulkarni',
            phone: '9845112233',
            email: const Value('raghavendra@darvigroup.in'),
            role: 'cashier',
            designation: 'Nursery Employee',
            department: const Value('Nursery'),
            loginPin: '2233',
            baseSalary: const Value(24000.0),
            isActive: const Value(true),
          ),
        ], mode: InsertMode.insertOrIgnore);
      });
    }
  }

  Future<void> _ensureDefaultUsers() async {
    final existingUsers = await db.customSelect('SELECT COUNT(*) as count FROM users').getSingle();
    if ((existingUsers.data['count'] as num) == 0) {
      final nowSeconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;

      // Primary Admin account: darvigroup@gmail.com
      const adminSalt = 'darvi_salt_admin';
      final adminPasswordHash = HashHelper.hashCredential('admin123', adminSalt);
      final adminPinHash = HashHelper.hashCredential('9988', adminSalt);
      await db.customStatement('''
        INSERT INTO users (id, workspace_id, name, username, email, phone, role, is_active, password_hash, pin_hash, salt, created_at)
        VALUES (1, 1, 'Darvi Administrator', 'darvigroup@gmail.com', 'darvigroup@gmail.com', '9986890777', 'admin', 1, ?, ?, ?, ?)
      ''', [adminPasswordHash, adminPinHash, adminSalt, nowSeconds]);

      await db.customStatement('''
        INSERT INTO user_activity_logs (workspace_id, user_id, username, module, action, details, created_at)
        VALUES (1, 1, 'darvigroup@gmail.com', 'system', 'seed', 'Initialized Darvi Group Agri Tech workspace admin', ?)
      ''', [nowSeconds]);
    }
  }

  Future<void> _ensureSettings() async {
    final existing = await (db.select(db.appSettings)..where((tbl) => tbl.id.equals(1))).getSingleOrNull();
    if (existing == null) {
      await db.into(db.appSettings).insert(
            AppSettingsCompanion.insert(
              id: const Value(1),
              storeName: const Value(DarviCorporateInfo.businessName),
              currency: const Value(DarviCorporateInfo.currency),
              taxEnabled: const Value(true),
              taxRate: const Value(0.18),
              receiptHeader: const Value(
                '${DarviCorporateInfo.businessName}\n${DarviCorporateInfo.address}\nGSTIN: ${DarviCorporateInfo.gstin} | Ph: ${DarviCorporateInfo.phone}',
              ),
              receiptFooter: const Value(
                '${DarviCorporateInfo.receiptSlogan}\n${DarviCorporateInfo.receiptTerms}',
              ),
              language: const Value('en'),
              allowNegativeStock: const Value(false),
              cashierPin: const Value('1234'),
              adminPassword: const Value('admin123'),
            ),
          );
    } else {
      await (db.update(db.appSettings)..where((tbl) => tbl.id.equals(1))).write(
            AppSettingsCompanion(
              storeName: const Value(DarviCorporateInfo.businessName),
              currency: const Value(DarviCorporateInfo.currency),
              taxEnabled: const Value(true),
              taxRate: const Value(0.18),
              receiptHeader: const Value(
                '${DarviCorporateInfo.businessName}\n${DarviCorporateInfo.address}\nGSTIN: ${DarviCorporateInfo.gstin} | Ph: ${DarviCorporateInfo.phone}',
              ),
              receiptFooter: const Value(
                '${DarviCorporateInfo.receiptSlogan}\n${DarviCorporateInfo.receiptTerms}',
              ),
            ),
          );
    }
  }

  Future<void> _ensureProductImages() async {
    for (final entry in _productImageUrls.entries) {
      final rows = await (db.select(db.products)..where((t) => t.sku.equals(entry.key))).get();
      for (final row in rows) {
        if (row.imagePath == null) {
          await (db.update(db.products)..where((t) => t.id.equals(row.id))).write(
            ProductsCompanion(imagePath: Value(entry.value)),
          );
        }
      }
    }
  }

  Future<void> _seedCategoriesAndProducts() async {
    // Remove legacy dummy grocery products & categories if present
    await db.customStatement(
      "DELETE FROM products WHERE sku LIKE 'BEV%' OR sku LIKE 'SNK%' OR sku LIKE 'DAR%' OR sku LIKE 'HSH%' OR sku LIKE 'PRS%'",
    );
    await db.customStatement(
      "DELETE FROM categories WHERE name IN ('Beverages', 'Snacks', 'Dairy', 'Household', 'Personal Care')",
    );

    final categories = [
      'Timber & Agroforestry',
      'Fruit Saplings',
      'Ornamental & Indoor',
      'Organic Fertilizers & Soil',
      'Seeds & Nursery Pots',
    ];
    final categoryIds = <String, int>{};

    for (final name in categories) {
      final id = await db
          .into(db.categories)
          .insert(CategoriesCompanion.insert(name: name), mode: InsertMode.insertOrIgnore);
      if (id > 0) {
        categoryIds[name] = id;
      }
    }

    final existing = await db.select(db.categories).get();
    for (final category in existing) {
      categoryIds[category.name] = category.id;
    }

    final now = DateTime.now();
    final existingProducts = await db.select(db.products).get();
    if (existingProducts.isNotEmpty) {
      return;
    }
    final existingSkus = existingProducts.map((p) => p.sku).toSet();

    final products = <ProductsCompanion>[
      // Timber & Agroforestry (HSN 0602, 0% GST)
      _product(name: 'Red Sandalwood Sapling', sku: 'PLT-TMB-001', barcode: '890600100101', categoryId: categoryIds['Timber & Agroforestry'], cost: 120, price: 220, stockQty: 150, lowStockThreshold: 20, unit: 'sapling', hsnCode: '0602', gstRate: 0.0),
      _product(name: 'Malabar Neem Sapling', sku: 'PLT-TMB-002', barcode: '890600100102', categoryId: categoryIds['Timber & Agroforestry'], cost: 35, price: 75, stockQty: 300, lowStockThreshold: 40, unit: 'sapling', hsnCode: '0602', gstRate: 0.0),
      _product(name: 'Burma Teak Sapling', sku: 'PLT-TMB-003', barcode: '890600100103', categoryId: categoryIds['Timber & Agroforestry'], cost: 45, price: 95, stockQty: 240, lowStockThreshold: 30, unit: 'sapling', hsnCode: '0602', gstRate: 0.0),
      _product(name: 'African Mahogany Sapling', sku: 'PLT-TMB-004', barcode: '890600100104', categoryId: categoryIds['Timber & Agroforestry'], cost: 55, price: 120, stockQty: 180, lowStockThreshold: 25, unit: 'sapling', hsnCode: '0602', gstRate: 0.0),
      // Fruit Saplings (HSN 0602, 0% GST)
      _product(name: 'Kesar Mango Grafted Plant', sku: 'PLT-FRT-001', barcode: '890600100201', categoryId: categoryIds['Fruit Saplings'], cost: 90, price: 180, stockQty: 120, lowStockThreshold: 15, unit: 'plant', hsnCode: '0602', gstRate: 0.0),
      _product(name: 'Thai Pink Guava Sapling', sku: 'PLT-FRT-002', barcode: '890600100202', categoryId: categoryIds['Fruit Saplings'], cost: 65, price: 140, stockQty: 95, lowStockThreshold: 15, unit: 'sapling', hsnCode: '0602', gstRate: 0.0),
      _product(name: 'Tissue Culture Banana G9', sku: 'PLT-FRT-003', barcode: '890600100203', categoryId: categoryIds['Fruit Saplings'], cost: 18, price: 38, stockQty: 500, lowStockThreshold: 50, unit: 'sapling', hsnCode: '0602', gstRate: 0.0),
      _product(name: 'Kagzi Lemon Sapling', sku: 'PLT-FRT-004', barcode: '890600100204', categoryId: categoryIds['Fruit Saplings'], cost: 50, price: 110, stockQty: 85, lowStockThreshold: 12, unit: 'sapling', hsnCode: '0602', gstRate: 0.0),
      // Ornamental & Indoor (HSN 0602, 0% GST)
      _product(name: 'Areca Palm (3ft Pot)', sku: 'PLT-ORN-001', barcode: '890600100301', categoryId: categoryIds['Ornamental & Indoor'], cost: 160, price: 320, stockQty: 45, lowStockThreshold: 8, unit: 'pot', hsnCode: '0602', gstRate: 0.0),
      _product(name: 'Monstera Deliciosa', sku: 'PLT-ORN-002', barcode: '890600100302', categoryId: categoryIds['Ornamental & Indoor'], cost: 220, price: 450, stockQty: 30, lowStockThreshold: 5, unit: 'pot', hsnCode: '0602', gstRate: 0.0),
      _product(name: 'Snake Plant (Sansevieria)', sku: 'PLT-ORN-003', barcode: '890600100303', categoryId: categoryIds['Ornamental & Indoor'], cost: 95, price: 210, stockQty: 65, lowStockThreshold: 10, unit: 'pot', hsnCode: '0602', gstRate: 0.0),
      _product(name: 'Fiddle Leaf Fig', sku: 'PLT-ORN-004', barcode: '890600100304', categoryId: categoryIds['Ornamental & Indoor'], cost: 280, price: 550, stockQty: 22, lowStockThreshold: 5, unit: 'pot', hsnCode: '0602', gstRate: 0.0),
      // Organic Fertilizers & Soil (HSN 3101 / 5305, 5% GST)
      _product(name: 'Vermicompost 5kg Bag', sku: 'PLT-FRZ-001', barcode: '890600100401', categoryId: categoryIds['Organic Fertilizers & Soil'], cost: 75, price: 140, stockQty: 110, lowStockThreshold: 15, unit: 'bag', hsnCode: '3101', gstRate: 5.0),
      _product(name: 'Neem Cake Powder 2kg', sku: 'PLT-FRZ-002', barcode: '890600100402', categoryId: categoryIds['Organic Fertilizers & Soil'], cost: 65, price: 125, stockQty: 80, lowStockThreshold: 12, unit: 'pack', hsnCode: '2306', gstRate: 5.0),
      _product(name: 'Cocopeat Block 5kg', sku: 'PLT-FRZ-003', barcode: '890600100403', categoryId: categoryIds['Organic Fertilizers & Soil'], cost: 110, price: 210, stockQty: 70, lowStockThreshold: 10, unit: 'block', hsnCode: '5305', gstRate: 5.0),
      _product(name: 'Panchagavya Bio-Tonic 1L', sku: 'PLT-FRZ-004', barcode: '890600100404', categoryId: categoryIds['Organic Fertilizers & Soil'], cost: 130, price: 250, stockQty: 48, lowStockThreshold: 8, unit: 'bottle', hsnCode: '3101', gstRate: 5.0),
      // Seeds & Nursery Pots
      _product(name: 'Hybrid Marigold Seeds 50g', sku: 'PLT-SED-001', barcode: '890600100501', categoryId: categoryIds['Seeds & Nursery Pots'], cost: 90, price: 175, stockQty: 60, lowStockThreshold: 10, unit: 'pack', hsnCode: '1209', gstRate: 0.0),
      _product(name: 'Drip Irrigation Emitter Kit (50pc)', sku: 'PLT-POT-001', barcode: '890600100502', categoryId: categoryIds['Seeds & Nursery Pots'], cost: 190, price: 350, stockQty: 40, lowStockThreshold: 6, unit: 'kit', hsnCode: '8424', gstRate: 12.0),
      _product(name: 'Terracotta Nursery Pot 10-inch', sku: 'PLT-POT-002', barcode: '890600100503', categoryId: categoryIds['Seeds & Nursery Pots'], cost: 70, price: 140, stockQty: 90, lowStockThreshold: 15, unit: 'piece', hsnCode: '6914', gstRate: 12.0),
      _product(name: 'UV Grow Bag 12x12 (Pack of 10)', sku: 'PLT-POT-003', barcode: '890600100504', categoryId: categoryIds['Seeds & Nursery Pots'], cost: 110, price: 220, stockQty: 75, lowStockThreshold: 12, unit: 'pack', hsnCode: '3923', gstRate: 18.0),
    ];

    final newProducts = products.where((p) => !existingSkus.contains(p.sku.value)).toList();
    if (newProducts.isEmpty) {
      await _ensureProductImages();
      return;
    }

    await db.batch((batch) {
      for (final product in newProducts) {
        batch.insert(db.products, product, mode: InsertMode.insertOrIgnore);
      }
    });

    await _ensureProductImages();

    final allProducts = await db.select(db.products).get();
    await db.batch((batch) {
      for (final product in allProducts.where((p) => !existingSkus.contains(p.sku))) {
        batch.insert(
          db.stockMovements,
          StockMovementsCompanion.insert(
            productId: product.id,
            type: 'add',
            qtyChange: product.stockQty,
            reason: const Value('Initial plant catalog seed'),
            createdAt: Value(now),
          ),
        );
      }
    });
  }

  Future<void> _seedCustomersSuppliers() async {
    await db.batch((batch) {
      batch.insertAll(db.customers, [
        CustomersCompanion.insert(
          workspaceId: const Value(1),
          name: 'Walk-in Customer',
          phone: const Value('9988000000'),
          notes: const Value('Default counter customer'),
          balance: const Value(0),
        ),
      ], mode: InsertMode.insertOrIgnore);
    });
  }

  ProductsCompanion _product({
    required String name,
    required String sku,
    required String barcode,
    required int? categoryId,
    required double cost,
    required double price,
    required int stockQty,
    required int lowStockThreshold,
    String unit = 'piece',
    String? hsnCode,
    double gstRate = 0.0,
  }) {
    final now = DateTime.now();
    return ProductsCompanion.insert(
      name: name,
      sku: sku,
      barcode: Value(barcode),
      categoryId: Value(categoryId),
      cost: cost,
      price: price,
      stockQty: stockQty,
      lowStockThreshold: Value(lowStockThreshold),
      unit: Value(unit),
      imagePath: Value(_productImageUrls[sku]),
      createdAt: Value(now),
      updatedAt: Value(now),
      workspaceId: const Value(DarviCorporateInfo.primaryWorkspaceId),
      hsnCode: Value(hsnCode),
      gstRate: Value(gstRate),
    );
  }
}

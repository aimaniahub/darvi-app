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

    // 7. Seed Customers & Suppliers
    await _seedCustomersSuppliers();

    // 8. Seed Vikshha Agro Projects & Plots
    await _ensureVikshhaProjectsAndPlots();
  }

  Future<void> _ensureVikshhaProjectsAndPlots() async {
    final existingProjects = await db.select(db.projects).get();
    if (existingProjects.isEmpty) {
      await db.into(db.projects).insert(
            ProjectsCompanion.insert(
              id: const Value(1),
              workspaceId: DarviCorporateInfo.primaryWorkspaceId,
              name: 'Vikshha Agro Farmland - Phase 1',
              code: 'VK-P1',
              location: 'Gokul Road, Near Airport Bypass, Hubli, Karnataka',
              totalArea: const Value(25.5), // 25.5 acres
              totalPlots: const Value(45),
              description: const Value('Managed agro-forestry plots featuring Sandalwood, Mahogany and automated drip irrigation.'),
              status: const Value('active'),
            ),
            mode: InsertMode.insertOrIgnore,
          );

      await db.into(db.projects).insert(
            ProjectsCompanion.insert(
              id: const Value(2),
              workspaceId: DarviCorporateInfo.primaryWorkspaceId,
              name: 'Vikshha Organic Orchards - Phase 2',
              code: 'VK-P2',
              location: 'Dharwad High-Tech Agri Corridor, Karnataka',
              totalArea: const Value(18.0),
              totalPlots: const Value(30),
              description: const Value('High-density Kesar Mango and Malabar Neem plantation estate with resort amenities.'),
              status: const Value('active'),
            ),
            mode: InsertMode.insertOrIgnore,
          );
    }

    final existingPlots = await db.select(db.plots).get();
    if (existingPlots.isEmpty) {
      final now = DateTime.now();
      await db.batch((batch) {
        batch.insertAll(db.plots, [
          PlotsCompanion.insert(
            id: const Value(1),
            workspaceId: DarviCorporateInfo.primaryWorkspaceId,
            projectId: 1,
            plotNumber: 'A-01',
            uniquePlotId: 'VK-P1-A01',
            dimensions: '40 x 60 ft',
            areaSqFt: 2400.0,
            surveyNumber: const Value('Sy No 142/2A'),
            status: const Value('available'),
            basePrice: 500.0, // Rs 500 per sq ft
            totalPrice: 1200000.0, // Rs 12 Lakhs
            cropType: const Value('Sandalwood & Mahogany'),
            plantationDetails: const Value('25 Sandalwood saplings with automated Netafim drip system'),
            notes: const Value('East-facing premium corner plot'),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
          PlotsCompanion.insert(
            id: const Value(2),
            workspaceId: DarviCorporateInfo.primaryWorkspaceId,
            projectId: 1,
            plotNumber: 'A-02',
            uniquePlotId: 'VK-P1-A02',
            dimensions: '60 x 80 ft',
            areaSqFt: 4800.0,
            surveyNumber: const Value('Sy No 142/2B'),
            status: const Value('available'),
            basePrice: 500.0,
            totalPrice: 2400000.0, // Rs 24 Lakhs
            cropType: const Value('Teakwood & Fruit Trees'),
            plantationDetails: const Value('50 Red Teakwood and Guava trees with organic mulching'),
            notes: const Value('Adjacent to main 30-ft internal avenue road'),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
          PlotsCompanion.insert(
            id: const Value(3),
            workspaceId: DarviCorporateInfo.primaryWorkspaceId,
            projectId: 1,
            plotNumber: 'A-03',
            uniquePlotId: 'VK-P1-A03',
            dimensions: '40 x 60 ft',
            areaSqFt: 2400.0,
            surveyNumber: const Value('Sy No 142/3'),
            status: const Value('reserved'),
            basePrice: 500.0,
            totalPrice: 1200000.0,
            cropType: const Value('Sandalwood'),
            plantationDetails: const Value('25 Sandalwood trees planted 2025'),
            notes: const Value('Token advance received, token hold for 7 days'),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
          PlotsCompanion.insert(
            id: const Value(4),
            workspaceId: DarviCorporateInfo.primaryWorkspaceId,
            projectId: 2,
            plotNumber: 'B-01',
            uniquePlotId: 'VK-P2-B01',
            dimensions: '50 x 100 ft',
            areaSqFt: 5000.0,
            surveyNumber: const Value('Sy No 89/1'),
            status: const Value('available'),
            basePrice: 450.0,
            totalPrice: 2250000.0,
            cropType: const Value('Organic Kesar Mango & Neem'),
            plantationDetails: const Value('40 Grafted Kesar Mango trees with solar sensor drip'),
            notes: const Value('Panoramic hill view, club house access'),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        ], mode: InsertMode.insertOrIgnore);
      });
    }

    // Ensure sample Farmland CRM leads
    final existingLeads = await db.select(db.leads).get();
    if (existingLeads.isEmpty) {
      final now = DateTime.now();
      await db.batch((batch) {
        batch.insertAll(db.leads, [
          LeadsCompanion.insert(
            id: const Value(1),
            workspaceId: DarviCorporateInfo.primaryWorkspaceId,
            name: 'Ramesh Kulkarni',
            phone: '9845112233',
            email: const Value('ramesh.kulkarni@example.com'),
            source: const Value('Agri Expo'),
            interestedProjectId: const Value(1),
            budget: const Value(1500000.0),
            requirements: const Value('Looking for 2400 sq ft plot with Sandalwood plantation for retirement.'),
            stage: const Value('site_visit'),
            assignedEmployeeId: const Value(1),
            nextFollowUpDate: Value(now.add(const Duration(days: 2))),
            notes: const Value('Site visit scheduled for coming Sunday morning 10 AM.'),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
          LeadsCompanion.insert(
            id: const Value(2),
            workspaceId: DarviCorporateInfo.primaryWorkspaceId,
            name: 'Ananya Patil',
            phone: '9448223344',
            email: const Value('ananya.patil@example.com'),
            source: const Value('Digital Ads'),
            interestedProjectId: const Value(2),
            budget: const Value(2500000.0),
            requirements: const Value('Interested in 5000 sq ft Mango orchard for weekend farming.'),
            stage: const Value('interested'),
            assignedEmployeeId: const Value(2),
            nextFollowUpDate: Value(now.add(const Duration(days: 1))),
            notes: const Value('Sent Vikshha Phase 2 brochure over WhatsApp.'),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        ], mode: InsertMode.insertOrIgnore);
      });
    }

    // Ensure sample site visits
    try {
      final existingVisits = await db.select(db.siteVisits).get();
      if (existingVisits.isEmpty) {
        final now = DateTime.now();
        await db.into(db.siteVisits).insert(
              SiteVisitsCompanion.insert(
                id: const Value(1),
                workspaceId: DarviCorporateInfo.primaryWorkspaceId,
                leadId: 1,
                projectId: const Value(1),
                plotId: const Value(1),
                scheduledDate: now.add(const Duration(days: 2)),
                conductedByEmployeeId: const Value(1),
                feedback: const Value('Customer interested in soil health report and boundary fencing.'),
                status: const Value('scheduled'),
                createdAt: Value(now),
              ),
              mode: InsertMode.insertOrIgnore,
            );
      }
    } catch (_) {}

    // Ensure sample CRM follow-ups
    try {
      final existingFollowUps = await db.customSelect('SELECT id FROM crm_follow_ups;').get();
      if (existingFollowUps.isEmpty) {
        final nowSeconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        final dueTomorrowSeconds = nowSeconds + 86400;
        await db.customStatement('''
          INSERT OR IGNORE INTO crm_follow_ups (
            id, workspace_id, lead_id, employee_id, scheduled_date, status, remarks, created_at
          ) VALUES (
            1, 1, 1, 1, ?, 'pending', 'Confirm weekend site visit logistics and vehicle pickup', ?
          );
        ''', [dueTomorrowSeconds, nowSeconds]);
      }
    } catch (_) {}

    // Ensure sample Quotation
    try {
      final existingQuotes = await db.select(db.quotations).get();
      if (existingQuotes.isEmpty) {
        final now = DateTime.now();
        await db.into(db.quotations).insert(
              QuotationsCompanion.insert(
                id: const Value(1),
                workspaceId: DarviCorporateInfo.primaryWorkspaceId,
                quotationNumber: 'QT-2026-0001',
                customerName: 'Ramesh Kulkarni',
                customerPhone: '9845112233',
                leadId: const Value(1),
                quotationDate: Value(now),
                validUntil: now.add(const Duration(days: 15)),
                subtotal: 1200000.0,
                totalAmount: 1200000.0,
                status: const Value('sent'),
                terms: const Value('Valid for 15 days. Payment schedule as per agreement milestone.'),
                notes: const Value('Quotation for Farmland Plot VK-P1-A01 (2400 sq ft) with Sandalwood plantation.'),
                createdAt: Value(now),
              ),
              mode: InsertMode.insertOrIgnore,
            );
        await db.into(db.quotationItems).insert(
              QuotationItemsCompanion.insert(
                quotationId: 1,
                itemType: const Value('plot'),
                referenceId: const Value(1),
                description: 'Plot VK-P1-A01 (2400 sq ft Sandalwood Estate)',
                quantity: const Value(1.0),
                unitPrice: 1200000.0,
                total: 1200000.0,
              ),
              mode: InsertMode.insertOrIgnore,
            );
      }
    } catch (_) {}

    // Ensure sample Plot Booking
    try {
      final existingBookings = await db.select(db.plotBookings).get();
      if (existingBookings.isEmpty) {
        final now = DateTime.now();
        await db.into(db.plotBookings).insert(
              PlotBookingsCompanion.insert(
                id: const Value(1),
                workspaceId: DarviCorporateInfo.primaryWorkspaceId,
                bookingNumber: 'BK-2026-0001',
                plotId: 3, // Plot A-03
                customerId: 1,
                employeeId: const Value(1),
                bookingDate: Value(now),
                totalPlotValue: 1200000.0,
                bookingAmount: 100000.0,
                paymentAccountId: const Value(1),
                paymentMode: const Value('upi'),
                referenceNo: const Value('UPI/2026/99812'),
                status: const Value('booked'),
                notes: const Value('Token advance paid. Balance in 3 milestone installments.'),
                createdAt: Value(now),
              ),
              mode: InsertMode.insertOrIgnore,
            );
        await db.into(db.bookingInstallments).insert(
              BookingInstallmentsCompanion.insert(
                bookingId: 1,
                installmentNumber: 1,
                title: 'Token Advance',
                dueDate: now,
                amount: 100000.0,
                paidAmount: const Value(100000.0),
                paidDate: Value(now),
              ),
              mode: InsertMode.insertOrIgnore,
            );
        await db.into(db.bookingInstallments).insert(
              BookingInstallmentsCompanion.insert(
                bookingId: 1,
                installmentNumber: 2,
                title: 'Agreement Milestone (40%)',
                dueDate: now.add(const Duration(days: 30)),
                amount: 480000.0,
                paidAmount: const Value(0.0),
              ),
              mode: InsertMode.insertOrIgnore,
            );
      }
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
          notes: const Value('Default customer'),
          balance: const Value(0),
        ),
        CustomersCompanion.insert(
          workspaceId: const Value(1),
          name: 'Karnataka Agro Agency',
          phone: const Value('9845012345'),
          notes: const Value('Wholesale buyer'),
          balance: const Value(0),
        ),
        CustomersCompanion.insert(
          workspaceId: const Value(1),
          name: 'Hubli Farmers Association',
          phone: const Value('9448098765'),
          notes: const Value('Cooperative society'),
          balance: const Value(500),
        ),
      ], mode: InsertMode.insertOrIgnore);

      batch.insertAll(db.suppliers, [
        SuppliersCompanion.insert(
          workspaceId: const Value(1),
          name: 'Hubli Agri Inputs Wholesale',
          phone: const Value('08362255441'),
        ),
        SuppliersCompanion.insert(
          workspaceId: const Value(1),
          name: 'Dharwad Seed Distributors',
          phone: const Value('08362441122'),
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

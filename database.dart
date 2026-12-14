import 'dart:convert';
import 'dart:io';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

// Raw SQL through Drift: no generated code required for this foundation.
class GameDatabase extends GeneratedDatabase {
  GameDatabase(QueryExecutor executor) : super(executor);
  @override int get schemaVersion => 6;
  @override Iterable<TableInfo<Table, dynamic>> get allTables => const [];
  @override List<DatabaseSchemaEntity> get allSchemaEntities => const [];
  @override MigrationStrategy get migration => MigrationStrategy(
    onCreate: (_) async {
      for (final sql in [...schema, ...upgrade2, ...upgrade3, ...upgrade4, ...upgrade5, ...upgrade6]) { await customStatement(sql); }
    },
    onUpgrade: (_, from, to) async {
      if (from < 2) { for (final sql in upgrade2) { await customStatement(sql); } }
      if (from < 3) { for (final sql in upgrade3) { await customStatement(sql); } }
      if (from < 4) { for (final sql in upgrade4) { await customStatement(sql); } }
      if (from < 5) { for (final sql in upgrade5) { await customStatement(sql); } }
      if (from < 6) { for (final sql in upgrade6) { await customStatement(sql); } }
    },
    beforeOpen: (_) async { await customStatement('PRAGMA foreign_keys = ON'); },
  );
  static const schema = [
    'CREATE TABLE player (id INTEGER PRIMARY KEY CHECK(id=1), cash INTEGER NOT NULL CHECK(cash>=0), level INTEGER NOT NULL CHECK(level>=1), xp INTEGER NOT NULL CHECK(xp>=0))',
    'CREATE TABLE warehouse (id INTEGER PRIMARY KEY CHECK(id=1), level INTEGER NOT NULL CHECK(level>=1), capacity INTEGER NOT NULL CHECK(capacity>0))',
    'CREATE TABLE farm_plots (id INTEGER PRIMARY KEY)',
    'CREATE TABLE products (id TEXT PRIMARY KEY, name TEXT NOT NULL, reference_kurus INTEGER NOT NULL CHECK(reference_kurus>0), payload TEXT NOT NULL)',
    'CREATE TABLE inventory (product_id TEXT PRIMARY KEY REFERENCES products(id), quantity INTEGER NOT NULL CHECK(quantity>=0))',
    'CREATE TABLE definitions (name TEXT PRIMARY KEY, payload TEXT NOT NULL)',
    'CREATE TABLE game_state (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
  ];
  static const upgrade2 = [
    'ALTER TABLE farm_plots ADD COLUMN crop_id TEXT REFERENCES products(id)',
    'ALTER TABLE farm_plots ADD COLUMN ready_at INTEGER',
    'ALTER TABLE farm_plots ADD COLUMN regrow_seconds INTEGER',
    'CREATE TABLE owned_facilities (id INTEGER PRIMARY KEY, type_id TEXT NOT NULL, level INTEGER NOT NULL DEFAULT 1 CHECK(level>=1), purchase_kurus INTEGER NOT NULL, upgrade_kurus INTEGER NOT NULL DEFAULT 0)',
    'CREATE TABLE earned_achievements (id TEXT PRIMARY KEY)',
    'CREATE TABLE farm_stats (id INTEGER PRIMARY KEY CHECK(id=1), harvested INTEGER NOT NULL DEFAULT 0)',
    'INSERT INTO farm_stats(id) VALUES (1)',
  ];
  static const upgrade3 = [
    'CREATE TABLE production_jobs (id INTEGER PRIMARY KEY AUTOINCREMENT, facility_id INTEGER NOT NULL REFERENCES owned_facilities(id), recipe_id TEXT NOT NULL, ready_at INTEGER NOT NULL, outputs TEXT NOT NULL, input_kurus INTEGER NOT NULL, output_kurus INTEGER NOT NULL)',
    'CREATE INDEX production_ready ON production_jobs(ready_at,id)',
    'CREATE TABLE facility_history (type_id TEXT PRIMARY KEY)',
    'INSERT OR IGNORE INTO facility_history SELECT DISTINCT type_id FROM owned_facilities',
    'CREATE TABLE production_stats (facility_id INTEGER PRIMARY KEY REFERENCES owned_facilities(id) ON DELETE CASCADE, batches INTEGER NOT NULL DEFAULT 0, input_kurus INTEGER NOT NULL DEFAULT 0, output_kurus INTEGER NOT NULL DEFAULT 0)',
  ];
  static const upgrade4 = [
    'CREATE TABLE consumption_jobs (id INTEGER PRIMARY KEY AUTOINCREMENT, facility_id INTEGER NOT NULL REFERENCES owned_facilities(id), recipe_id TEXT NOT NULL, ready_at INTEGER NOT NULL, input_kurus INTEGER NOT NULL, revenue_kurus INTEGER NOT NULL, xp INTEGER NOT NULL)',
    'CREATE INDEX consumption_ready ON consumption_jobs(ready_at,id)',
    'CREATE TABLE consumption_history (id INTEGER PRIMARY KEY, facility_id INTEGER NOT NULL, type_id TEXT NOT NULL, recipe_id TEXT NOT NULL, ready_at INTEGER NOT NULL, input_kurus INTEGER NOT NULL, revenue_kurus INTEGER NOT NULL)',
  ];
  static const upgrade5 = [
    'CREATE TABLE market_prices (product_id TEXT PRIMARY KEY REFERENCES products(id), price INTEGER NOT NULL CHECK(price>0), tick_at INTEGER NOT NULL, net INTEGER NOT NULL, seed INTEGER NOT NULL)',
    'CREATE TABLE market_history (product_id TEXT REFERENCES products(id), tick_at INTEGER NOT NULL, price INTEGER NOT NULL, PRIMARY KEY(product_id,tick_at))',
    'CREATE TABLE market_trades (id INTEGER PRIMARY KEY AUTOINCREMENT, product_id TEXT REFERENCES products(id), stamp INTEGER NOT NULL, quantity INTEGER NOT NULL CHECK(quantity>0), unit_price INTEGER NOT NULL, is_buy INTEGER NOT NULL)',
  ];
  static const upgrade6 = [
    'CREATE TABLE mining_plots (id INTEGER PRIMARY KEY, product_id TEXT REFERENCES products(id), ready_at INTEGER, CHECK((product_id IS NULL)=(ready_at IS NULL)))',
    'CREATE TABLE forest_plots (id INTEGER PRIMARY KEY, product_id TEXT REFERENCES products(id), ready_at INTEGER, CHECK((product_id IS NULL)=(ready_at IS NULL)))',
    'CREATE TABLE resource_stats (sector TEXT PRIMARY KEY, gathered INTEGER NOT NULL DEFAULT 0 CHECK(gathered>=0))',
    "INSERT INTO resource_stats(sector) VALUES ('mining'),('forest')",
  ];
  static Future<GameDatabase> open() async {
    final dir = await getApplicationDocumentsDirectory();
    return GameDatabase(NativeDatabase.createInBackground(File(p.join(dir.path, 'economy.sqlite'))));
  }
  Future<void> initialize() async {
    final manifest = jsonDecode(await rootBundle.loadString('assets/data/manifest.json')) as Map<String,dynamic>;
    final files = manifest['files'] as Map<String,dynamic>;
    final data = <String,dynamic>{};
    for (final name in files.keys) { data[name] = jsonDecode(await rootBundle.loadString('assets/data/$name')); }
    await importData(data, manifest['data_version'] as String);
  }
  Future<void> importData(Map<String,dynamic> data, String version) async {
    final params = {for(final row in data['game_parameters.json'] as List) row['Parametre']: row['Değer']};
    await transaction(() async {
      final existing = await customSelect("SELECT value FROM game_state WHERE key='data_version'").getSingleOrNull();
      if (existing != null && existing.read<String>('value') != version) {
        throw StateError('Veri sürümü değişti; güvenli geçiş henüz desteklenmiyor.');
      }
      for(final row in data['products.json'] as List) {
        await customStatement('INSERT INTO products VALUES (?,?,?,?) ON CONFLICT(id) DO UPDATE SET name=excluded.name, reference_kurus=excluded.reference_kurus,payload=excluded.payload', [row['Ürün ID'],row['Ad'],((row['Referans TL'] as num)*100).round(),jsonEncode(row)]);
      }
      for(final entry in data.entries) {
        await customStatement('INSERT INTO definitions VALUES (?,?) ON CONFLICT(name) DO UPDATE SET payload=excluded.payload',[entry.key,jsonEncode(entry.value)]);
      }
      if (existing == null) {
        await customStatement('INSERT INTO player VALUES (1,?,?,0)',[((params['Başlangıç nakit TL'] as num)*100).round(),params['Başlangıç seviye']]);
        await customStatement('INSERT INTO warehouse VALUES (1,1,?)',[params['Depo']]);
        for(var i=1;i<=(params['Tarla'] as int);i++) { await customStatement('INSERT INTO farm_plots(id) VALUES (?)',[i]); }
        await customStatement("INSERT INTO game_state VALUES ('data_version',?)",[version]);
      }
    });
  }
  Future<Map<String,int>> snapshot() async {
    final player=await customSelect('SELECT * FROM player').getSingle();
    final warehouse=await customSelect('SELECT * FROM warehouse').getSingle();
    final plots=await customSelect('SELECT COUNT(*) AS n FROM farm_plots').getSingle();
    final products=await customSelect('SELECT COUNT(*) AS n FROM products').getSingle();
    return {'cash':player.read<int>('cash'),'level':player.read<int>('level'),'xp':player.read<int>('xp'),'capacity':warehouse.read<int>('capacity'),'plots':plots.read<int>('n'),'products':products.read<int>('n')};
  }
}

import 'dart:convert';
import 'dart:math';
import 'package:drift/drift.dart';
import 'database.dart';

class FarmEngine {
  final GameDatabase db;
  FarmEngine(this.db);
  int now() => DateTime.now().toUtc().millisecondsSinceEpoch;
  Future<List<Map<String,dynamic>>> rows(String sql) async => (await db.customSelect(sql).get()).map((r)=>r.data).toList();
  Future<List<dynamic>> definitions(String name) async => jsonDecode((await db.customSelect('SELECT payload FROM definitions WHERE name=?',variables:[Variable.withString(name)]).getSingle()).read<String>('payload')) as List;
  Future<Map<String,dynamic>> params() async => {for(final r in await definitions('game_parameters.json')) r['Parametre'] as String:r['Değer']};
  Future<int> used() async => (await db.customSelect('SELECT COALESCE(SUM(quantity),0) AS n FROM inventory').getSingle()).read<int>('n');
  Future<void> debit(int cost) async {
    final d=await db.snapshot();
    if(cost<0 || d['cash']!<cost) throw StateError('Yetersiz nakit');
    await db.customStatement('UPDATE player SET cash=cash-?',[cost]);
  }
  Future<void> buyPlots(int count) => db.transaction(() async {
    if(count<1) throw StateError('Geçersiz adet');
    await debit((((await params())['Ek tarla TL'] as num)*100).round()*count);
    for(var i=0;i<count;i++) { await db.customStatement('INSERT INTO farm_plots DEFAULT VALUES'); }
  });
  Future<void> plant(String id,int count,bool care) => db.transaction(() async {
    final crop=(await definitions('crops.json')).firstWhere((r)=>r['Ürün ID']==id);
    final d=await db.snapshot();
    if(d['level']! < (crop['Seviye'] as int)) throw StateError('Seviye yetersiz');
    final empty=await rows('SELECT id FROM farm_plots WHERE crop_id IS NULL ORDER BY id');
    if(count<1 || count>empty.length) throw StateError('Boş tarla yetersiz');
    final cost=((crop['Tohum TL'] as num)*100*(care?1+((await params())['Bakım oranı'] as num):1)).round();
    await debit(cost*count);
    final ready=now()+(crop[care?'Bakımlı sn':'Normal sn'] as int)*1000;
    for(final plot in empty.take(count)) { await db.customStatement('UPDATE farm_plots SET crop_id=?,ready_at=?,regrow_seconds=? WHERE id=?',[id,ready,crop['Yeniden büyüme sn'],plot['id']]); }
  });
  Future<void> clearPlot(int id) => db.transaction(() async { await db.customStatement('UPDATE farm_plots SET crop_id=NULL,ready_at=NULL,regrow_seconds=NULL WHERE id=?',[id]); });
  Future<void> award(int xp,int cash) async {
    final d=await db.snapshot(); var level=d['level']!; var points=d['xp']!+xp;
    while(points >= (100*pow(level,1.7)).round()) { points-=(100*pow(level,1.7)).round(); level++; cash+=level*10000*(level%10==0?5:1); }
    await db.customStatement('UPDATE player SET level=?,xp=?,cash=cash+?',[level,points,cash]);
  }
  Future<int> harvest() => db.transaction(() async {
    final t=now(); final d=await db.snapshot(); final free=d['capacity']!-await used();
    final ready=(await rows('SELECT f.*,p.reference_kurus FROM farm_plots f JOIN products p ON p.id=f.crop_id ORDER BY f.ready_at,f.id')).where((r)=>(r['ready_at'] as int)<=t).take(max(0,free)).toList();
    var xp=0;
    for(final r in ready) {
      await db.customStatement('INSERT INTO inventory VALUES (?,1) ON CONFLICT(product_id) DO UPDATE SET quantity=quantity+1',[r['crop_id']]);
      xp+=max(1,((r['reference_kurus'] as int)/1000).round());
      final regrow=r['regrow_seconds'] as int?;
      if(regrow==null) { await db.customStatement('UPDATE farm_plots SET crop_id=NULL,ready_at=NULL,regrow_seconds=NULL WHERE id=?',[r['id']]); }
      else { await db.customStatement('UPDATE farm_plots SET ready_at=? WHERE id=?',[t+regrow*1000,r['id']]); }
    }
    await db.customStatement('UPDATE farm_stats SET harvested=harvested+?',[ready.length]);
    final total=(await rows('SELECT harvested FROM farm_stats')).single['harvested'] as int;
    var cash=0;
    for(final a in [(1,'first_harvest',10,5000),(1000,'1000_harvest',500,500000)]) {
      if(total>=a.$1 && !(await rows('SELECT id FROM earned_achievements')).any((r)=>r['id']==a.$2)) { await db.customStatement('INSERT INTO earned_achievements VALUES (?)',[a.$2]); xp+=a.$3; cash+=a.$4; }
    }
    await award(xp,cash); return ready.length;
  });
  Future<int> upgradeCost(int count) async {
    if(count<1) throw StateError('Geçersiz adet');
    final p=await params(); final level=(await rows('SELECT level FROM warehouse')).single['level'] as int;
    var sum=0;
    for(var i=0;i<count;i++) { sum+=((p['Depo geliştirme TL'] as num)*100*pow(1+(p['Depo geliştirme bileşik artış oranı'] as num),level-1+i)).round(); }
    return sum;
  }
  Future<void> upgrade(int count) => db.transaction(() async {
    await debit(await upgradeCost(count));
    await db.customStatement('UPDATE warehouse SET level=level+?,capacity=capacity+?',[count,count*((await params())['Depo seviye artışı'] as int)]);
  });
}

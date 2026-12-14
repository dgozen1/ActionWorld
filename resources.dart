import 'dart:math';
import 'database.dart';
import 'production.dart';

class ResourceEngine extends ProductionEngine {
  ResourceEngine(GameDatabase db, this.forest):super(db);
  final bool forest;
  String get table=>forest?'forest_plots':'mining_plots';
  String get stats=>forest?'forest':'mining';
  int get unlock=>forest?8:5;
  Future<List<dynamic>> options()=>definitions(forest?'forestry.json':'mining.json');
  Future<List<Map<String,dynamic>>> plots()=>rows('SELECT f.*,p.name FROM $table f LEFT JOIN products p ON p.id=f.product_id ORDER BY f.id');
  Future<void> expand(int count)=>db.transaction(() async {
    if(count<1 || (await db.snapshot())['level']!<unlock) throw StateError('Seviye veya adet geçersiz');
    final p=await params(); final first=(await plots()).isEmpty;
    final initial=p[forest?'Orman ilk alan adedi':'Maden ilk saha adedi'] as int;
    final extra=p[forest?'Orman ek alan TL':'Maden ek saha TL'] as num;
    final entry=p[forest?'Orman ilk alan TL':'Maden ilk saha bedeli'] as num;
    if(first && count!=1) throw StateError('Önce başlangıç paketini alın');
    await debit(((first?entry:extra*count)*100).round());
    for(var i=0;i<(first?initial:count);i++) {await db.customStatement('INSERT INTO $table DEFAULT VALUES');}
  });
  Future<void> startResource(String id,int count)=>db.transaction(() async {
    final r=(await options()).firstWhere((r)=>r['Ürün ID']==id);
    if((await db.snapshot())['level']!<max(unlock,r['Seviye'] as int)) throw StateError('Seviye yetersiz');
    final empty=(await plots()).where((r)=>r['product_id']==null).toList();
    if(count<1 || count>empty.length) throw StateError('Boş alan yetersiz');
    await debit(((r[forest?'Dikim TL':'Maliyet TL'] as num)*100).round()*count);
    final ready=now()+(r['Süre sn'] as int)*1000;
    for(final x in empty.take(count)) {await db.customStatement('UPDATE $table SET product_id=?,ready_at=? WHERE id=?',[id,ready,x['id']]);}
  });
  Future<void> cancelResource(int id)=>db.transaction(() async {
    await db.customStatement('UPDATE $table SET product_id=NULL,ready_at=NULL WHERE id=? AND ready_at>?',[id,now()]);
  });
  Future<int> gather({int? plotId})=>db.transaction(() async {
    final stamp=now(); final free=max(0,(await db.snapshot())['capacity']!-await used());
    final ready=(await rows('SELECT f.*,p.reference_kurus FROM $table f JOIN products p ON p.id=f.product_id WHERE ready_at<=$stamp ORDER BY ready_at,f.id')).where((r)=>plotId==null||r['id']==plotId).take(free).toList();
    var xp=0,cash=0;
    for(final r in ready){
      await db.customStatement('INSERT INTO inventory VALUES (?,1) ON CONFLICT(product_id) DO UPDATE SET quantity=quantity+1',[r['product_id']]);
      await db.customStatement('UPDATE $table SET product_id=NULL,ready_at=NULL WHERE id=?',[r['id']]);
      xp+=max(1,((r['reference_kurus'] as int)/1000).round());
    }
    await db.customStatement('UPDATE resource_stats SET gathered=gathered+? WHERE sector=?',[ready.length,stats]);
    final total=(await rows("SELECT gathered FROM resource_stats WHERE sector='$stats'")).single['gathered'] as int;
    final achievement='${stats}_10000';
    if(total>=10000 && !(await rows('SELECT id FROM earned_achievements')).any((r)=>r['id']==achievement)){
      await db.customStatement('INSERT INTO earned_achievements VALUES (?)',[achievement]);xp+=5000;cash+=5000000;
    }
    await award(xp,cash);return ready.length;
  });
}

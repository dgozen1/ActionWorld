import 'dart:convert';
import 'dart:math';
import 'database.dart';
import 'farm.dart';

class ProductionEngine extends FarmEngine {
  ProductionEngine(GameDatabase db):super(db);
  Future<Map<String,dynamic>> type(String id) async => Map<String,dynamic>.from((await definitions('facilities.json')).firstWhere((r)=>r['Tesis ID']==id && ['Çiftlik','Fabrikalar','Şehir Merkezi'].contains(r['Sektör'])));
  Future<Map<String,dynamic>> owned(int id) async => (await rows('SELECT * FROM owned_facilities WHERE id=$id')).single;
  Future<void> buy(String id) => db.transaction(() async {
    final t=await type(id); final p=await db.snapshot();
    if(p['level']! < t['Seviye']) throw StateError('Seviye yetersiz');
    final cost=((t['Alış TL'] as num)*100).round(); await debit(cost);
    await db.customStatement('INSERT INTO owned_facilities(type_id,purchase_kurus) VALUES (?,?)',[id,cost]);
    if(!(await rows('SELECT type_id FROM facility_history')).any((r)=>r['type_id']==id)) {
      await db.customStatement('INSERT INTO facility_history VALUES (?)',[id]); await award(max(1,(cost/100000).round()),0);
    }
  });
  int upgradePrice(Map<String,dynamic> f,Map<String,dynamic> t)=>((f['purchase_kurus'] as int)*(t['İlk geliştirme oranı'] as num)*pow(1.1,(f['level'] as int)-1)).round();
  Future<void> improve(int id) => db.transaction(() async {
    final f=await owned(id); final t=await type(f['type_id'] as String); final cost=upgradePrice(f,t); await debit(cost);
    await db.customStatement('UPDATE owned_facilities SET level=level+1,upgrade_kurus=upgrade_kurus+? WHERE id=?',[cost,id]); await award(max(1,(cost/100000).round()),0);
  });
  Future<void> start(int id,Map<String,int> orders) => db.transaction(() async {
    final f=await owned(id); final t=await type(f['type_id'] as String); final p=await db.snapshot();
    final city=t['Sektör']=='Şehir Merkezi'; final table=city?'consumption_jobs':'production_jobs';
    final jobs=await rows('SELECT id FROM $table WHERE facility_id=$id');
    final count=orders.values.fold<int>(0,(a,b)=>a+b);
    if(orders.isEmpty || orders.values.any((v)=>v<=0) || count>(f['level'] as int)-jobs.length) throw StateError('Boş kapasite yetersiz');
    final recipes=await definitions('recipes.json'); final stock={for(final r in await rows('SELECT * FROM inventory')) r['product_id'] as String:r['quantity'] as int};
    final prices={for(final r in await rows('SELECT * FROM products')) r['id'] as String:r['reference_kurus'] as int};
    final needs=<String,int>{}; final pending=<List<dynamic>>[]; final stamp=now();
    for(final e in orders.entries){
      final r=recipes.firstWhere((r)=>r['Reçete ID']==e.key && r['Tesis ID']==f['type_id'] && r['İşlem türü']==(city?'Tüketim':'Üretim'));
      if(p['level']! < r['Seviye']) throw StateError('Reçete kilitli');
      var input=0,output=0; final out=<String,int>{};
      for(final x in r['inputs']){final k=x['Ürün ID'] as String; final q=x['Miktar'] as int; needs[k]=(needs[k]??0)+q*e.value; input+=prices[k]!*q;}
      for(final x in r['outputs']){final k=x['Ürün ID'] as String; final q=x['Miktar'] as int; out[k]=(out[k]??0)+q; output+=prices[k]!*q;}
      final duration=((r['Süre sn'] as int)*1000/(1+(t['Hız artışı'] as num)*((f['level'] as int)-1))).ceil();
      for(var i=0;i<e.value;i++){pending.add(city?[id,e.key,stamp+duration,input,(output*1.3).round(),max(1,(output/1000).round())]:[id,e.key,stamp+duration,jsonEncode(out),input,output]);}
    }
    for(final e in needs.entries){if((stock[e.key]??0)<e.value) throw StateError('Hammadde yetersiz: ${e.key}');}
    for(final e in needs.entries){await db.customStatement('UPDATE inventory SET quantity=quantity-? WHERE product_id=?',[e.value,e.key]);}
    for(final j in pending){await db.customStatement(city?'INSERT INTO consumption_jobs(facility_id,recipe_id,ready_at,input_kurus,revenue_kurus,xp) VALUES (?,?,?,?,?,?)':'INSERT INTO production_jobs(facility_id,recipe_id,ready_at,outputs,input_kurus,output_kurus) VALUES (?,?,?,?,?,?)',j);}
  });
  Future<int> collect() => db.transaction(() async {
    var free=(await db.snapshot())['capacity']!-await used(); var n=0; final stamp=now();
    for(final j in await rows('SELECT * FROM production_jobs WHERE ready_at<=$stamp ORDER BY ready_at,id')){
      final out=Map<String,int>.from(jsonDecode(j['outputs'] as String)); final qty=out.values.fold<int>(0,(a,b)=>a+b);
      if(qty>free) break;
      for(final e in out.entries){await db.customStatement('INSERT INTO inventory VALUES (?,?) ON CONFLICT(product_id) DO UPDATE SET quantity=quantity+excluded.quantity',[e.key,e.value]);}
      await db.customStatement('INSERT INTO production_stats VALUES (?,1,?,?) ON CONFLICT(facility_id) DO UPDATE SET batches=batches+1,input_kurus=input_kurus+excluded.input_kurus,output_kurus=output_kurus+excluded.output_kurus',[j['facility_id'],j['input_kurus'],j['output_kurus']]);
      await db.customStatement('DELETE FROM production_jobs WHERE id=?',[j['id']]); await award(max(1,((j['output_kurus'] as int)/1000).round()),0); free-=qty;n++;
    }
    for(final j in await rows('SELECT c.*,f.type_id FROM consumption_jobs c JOIN owned_facilities f ON f.id=c.facility_id WHERE c.ready_at<=$stamp ORDER BY c.ready_at,c.id')){
      await db.customStatement('INSERT INTO consumption_history VALUES (?,?,?,?,?,?,?)',[j['id'],j['facility_id'],j['type_id'],j['recipe_id'],j['ready_at'],j['input_kurus'],j['revenue_kurus']]);
      await award(j['xp'] as int,j['revenue_kurus'] as int);
      await db.customStatement('DELETE FROM consumption_jobs WHERE id=?',[j['id']]); n++;
    }return n;
  });
  Future<void> cancel(int id,{bool city=false}) => db.transaction(() async {await db.customStatement('DELETE FROM ${city?"consumption_jobs":"production_jobs"} WHERE id=? AND ready_at>?',[id,now()]);});
  Future<void> sell(int id) => db.transaction(() async {
    final f=await owned(id); if((await rows('SELECT id FROM production_jobs WHERE facility_id=$id UNION ALL SELECT id FROM consumption_jobs WHERE facility_id=$id')).isNotEmpty) throw StateError('Tesis dolu');
    final value=(((f['purchase_kurus'] as int)+(f['upgrade_kurus'] as int))*.75).round();
    await db.customStatement('DELETE FROM owned_facilities WHERE id=?',[id]); await db.customStatement('UPDATE player SET cash=cash+?',[value]);
  });
}

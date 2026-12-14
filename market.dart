import 'dart:convert';
import 'dart:math';
import 'database.dart';
import 'farm.dart';

class MarketEngine extends FarmEngine {
  MarketEngine(GameDatabase db):super(db);
  Future<Map<String,dynamic>> config() async => Map<String,dynamic>.from((await definitions('markets.json')).firstWhere((r)=>r['Piyasa']=='Pazar'));
  Future<void> tick() => db.transaction(() async {
    final c=await config(); final step=(c['Adım sn'] as int)*1000; final t=now();
    await db.customStatement('INSERT OR IGNORE INTO market_prices SELECT id,reference_kurus,?,0,1 FROM products',[t]);
    final items=await rows('SELECT m.*,p.reference_kurus FROM market_prices m JOIN products p ON p.id=m.product_id');
    for(final r in items){
      final id=r['product_id']; final ref=r['reference_kurus'] as int; var price=r['price'] as int; var at=r['tick_at'] as int; var net=r['net'] as int; var seed=r['seed'] as int;
      double noise(){seed=(seed*48271)%2147483647;return seed/2147483647*2-1;}
      if(seed==1) {seed=id.toString().codeUnits.fold<int>(17,(a,b)=>(a*31+b)%2147483647);}
      final lower=max(1,(ref*(c['Alt çarpan'] as num)).ceil()); final upper=max(lower,(ref*(c['Üst çarpan'] as num)).floor());
      while(at+step<=t){
        at+=step;
        final delta=noise()*(c['Rastgele hareket'] as num)+noise()*(c['Sanal arz-talep'] as num)+(ref-price)/price*(c['Referansa dönüş'] as num)+(net/(c['Referans işlem hacmi'] as num)).clamp(-1,1)*(c['Oyuncu etkisi'] as num);
        final limit=c['Adım sınırı'] as num;
        price=(price*(1+delta.clamp(-limit,limit))).round().clamp(max(lower,(price*(1-limit)).ceil()),min(upper,(price*(1+limit)).floor())).toInt(); net=0;
        if(at>=t-(c['Geçmiş gün'] as int)*86400000){await db.customStatement('INSERT OR REPLACE INTO market_history VALUES (?,?,?)',[id,at,price]);}
      }
      await db.customStatement('UPDATE market_prices SET price=?,tick_at=?,net=?,seed=? WHERE product_id=?',[price,at,net,seed,id]);
    }
    await db.customStatement('DELETE FROM market_history WHERE tick_at<?',[t-(c['Geçmiş gün'] as int)*86400000]);
  });
  Future<List<Map<String,dynamic>>> quotes() async {await tick();return rows('SELECT p.*,m.price,COALESCE(i.quantity,0) AS quantity FROM products p JOIN market_prices m ON m.product_id=p.id LEFT JOIN inventory i ON i.product_id=p.id ORDER BY p.name');}
  Future<int> unitPrice(int price,bool buy) async => buy?(price*(1+((await config())['Alış primi'] as num))).round():price;
  Future<void> trade(String id,int quantity,bool buy,int quoted) async {
    await tick();
    await db.transaction(() async {
      if(quantity<=0)throw StateError('Geçersiz adet');
      final r=(await quotes()).firstWhere((r)=>r['id']==id); final price=await unitPrice(r['price'] as int,buy); if(price!=quoted)throw StateError('Fiyat değişti, yeniden onaylayın.');
      final state=await db.snapshot(); final total=price*quantity;
      if(buy){final p=jsonDecode(r['payload'] as String);if(state['level']!<(p['Pazar alış seviyesi'] as int))throw StateError('Ürün kilitli');if(await used()+quantity>state['capacity']!)throw StateError('Depo dolu');await debit(total);await db.customStatement('INSERT INTO inventory VALUES (?,?) ON CONFLICT(product_id) DO UPDATE SET quantity=quantity+excluded.quantity',[id,quantity]);}
      else {if((r['quantity'] as int)<quantity)throw StateError('Stok yetersiz');await db.customStatement('UPDATE inventory SET quantity=quantity-? WHERE product_id=?',[quantity,id]);await db.customStatement('UPDATE player SET cash=cash+?',[total]);}
      await db.customStatement('UPDATE market_prices SET net=net+? WHERE product_id=?',[buy?quantity:-quantity,id]);
      await db.customStatement('INSERT INTO market_trades(product_id,stamp,quantity,unit_price,is_buy) VALUES (?,?,?,?,?)',[id,now(),quantity,price,buy?1:0]);
    });
  }
}

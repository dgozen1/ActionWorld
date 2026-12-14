import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:economy_simulator/database.dart';
void main(){
 test('initial state and repeat import preserve cash',() async {
 final db=GameDatabase(NativeDatabase.memory());
 addTearDown(db.close);
 final data=<String,dynamic>{'game_parameters.json':[{'Parametre':'Başlangıç nakit TL','Değer':1000},{'Parametre':'Başlangıç seviye','Değer':1},{'Parametre':'Tarla','Değer':10},{'Parametre':'Depo','Değer':500}], 'products.json':[{'Ürün ID':'P1','Ad':'Test','Referans TL':8}]};
 await db.importData(data,'test');
 expect(await db.snapshot(),{'cash':100000,'level':1,'xp':0,'capacity':500,'plots':10,'products':1});
 await db.customStatement('UPDATE player SET cash=123');
 await db.importData(data,'test');
 expect((await db.snapshot())['cash'],123);
 await expectLater(db.importData(data,'new'),throwsStateError);
 });
}

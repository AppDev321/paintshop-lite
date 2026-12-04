import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/lite_repository_providers.dart';
import '../../billing/models/lite_payment.dart';
import '../data/lite_khata_repository.dart';
import '../models/khata.dart';

final khataControllerProvider = Provider<KhataController>(
  (ref) => KhataController(ref.watch(liteKhataRepositoryProvider)),
);

class KhataController {
  KhataController(this._repo);
  final LiteKhataRepository _repo;

  KhataPerson _person(PainterBalance p) => KhataPerson(
    p.id,p.name,p.phone,p.remaining,0,earned:p.earned,paid:p.paid);

  Future<List<KhataPerson>> people(bool painter,String search,{int offset=0}) async =>
      painter ? (await _repo.painters(search,offset:offset)).map(_person).toList()
          : _repo.customers(search,offset:offset);

  Future<KhataPerson> person(bool painter,String id) async =>
      painter ? _person(await _repo.painterBalance(id)) : _repo.customer(id);

  Future<List<KhataEntry>> history(bool painter,String id,{
    int offset=0,int limit=50,String startDate='',String endDate='',
  }) => painter
      ? _repo.painterHistory(id,offset:offset,limit:limit,startDate:startDate,endDate:endDate)
      : _repo.history(id,offset:offset,limit:limit,startDate:startDate,endDate:endDate);

  Future<void> savePerson(bool painter,String name,String phone,{String? id}) async {
    if(painter) {
      await _repo.savePainter(name,phone,id:id);
    } else {
      await _repo.saveCustomer(name,phone,id:id);
    }
  }

  Future<void> addPreviousDue(String id,int amount,{String notes=''}) =>
      _repo.addPreviousDue(id,amount,notes:notes);

  Future<void> move(bool painter,String id,LitePayment payment,{String notes=''}) =>
      painter ? _repo.payPainter(id,payment,notes:notes) : _repo.recover(id,payment,notes:notes);
}

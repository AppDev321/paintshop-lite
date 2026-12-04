String customerDueSql(String shop, String customer) => '''
coalesce((SELECT sum(amount) FROM customer_previous_dues
               WHERE shop_id=$shop AND customer_id=$customer AND status='confirmed'),0)
             + coalesce((SELECT sum(total) FROM bills
               WHERE shop_id=$shop AND customer_id=$customer AND status='confirmed'),0)
             - coalesce((SELECT sum(p.amount) FROM bill_payments p
               JOIN bills b ON b.shop_id=p.shop_id AND b.id=p.bill_id
               WHERE b.shop_id=$shop AND b.customer_id=$customer AND b.status='confirmed'
                 AND p.status='confirmed'),0)
             + coalesce((SELECT sum(f.amount) FROM refunds f
               JOIN bills b ON b.shop_id=f.shop_id AND b.id=f.bill_id
               WHERE b.shop_id=$shop AND b.customer_id=$customer AND b.status='confirmed'
                 AND f.status='confirmed' AND f.return_id IS NULL),0)
             - coalesce((SELECT sum(amount) FROM customer_payments
               WHERE shop_id=$shop AND customer_id=$customer AND status='confirmed'),0)
             - coalesce((SELECT sum(r.credit_offset) FROM returns r
               JOIN bills b ON b.shop_id=r.shop_id AND b.id=r.bill_id
               WHERE b.shop_id=$shop AND b.customer_id=$customer AND b.status='confirmed'
                 AND r.status='confirmed'),0)
''';

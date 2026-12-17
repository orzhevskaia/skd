-- Запуск после 01_create_tables.sql на пустой тестовой базе.
-- Все тестовые строки откатываются; identity-счётчики могут продвинуться.
BEGIN;
DO $$
DECLARE r integer; u integer; m integer; q integer; a integer;
BEGIN
 INSERT INTO role(role_name) VALUES ('Пользователь') RETURNING role_id INTO r;
 INSERT INTO app_user(login,full_name,department,role_id) VALUES ('test','Тест','ИТ',r) RETURNING user_id INTO u;
 INSERT INTO data_mart(mart_name,source,schema_name,refresh_frequency,developer_id) VALUES ('Тест','DWH','public','ежедневно',u) RETURNING mart_id INTO m;
 INSERT INTO dq_rule(rule_name,check_type,frequency,mart_id) VALUES ('Тест','Полнота','ежедневно',m) RETURNING rule_id INTO q;
 INSERT INTO access_request(business_justification,requester_id,mart_id) VALUES ('Тест ограничений',u,m) RETURNING request_id INTO a;
 RAISE NOTICE 'Корректные данные для декларативных ограничений приняты';
 BEGIN INSERT INTO role(role_name) VALUES ('Пользователь'); RAISE EXCEPTION 'UNIQUE не сработал'; EXCEPTION WHEN unique_violation THEN RAISE NOTICE 'OK: UNIQUE роли'; END;
 BEGIN INSERT INTO app_user(login,full_name,department,role_id) VALUES ('bad','Тест','ИТ',-1); RAISE EXCEPTION 'FK не сработал'; EXCEPTION WHEN foreign_key_violation THEN RAISE NOTICE 'OK: FK'; END;
 BEGIN UPDATE dq_rule SET weight=11 WHERE rule_id=q; RAISE EXCEPTION 'CHECK не сработал'; EXCEPTION WHEN check_violation THEN RAISE NOTICE 'OK: вес'; END;
 BEGIN UPDATE dq_rule SET error_threshold=101 WHERE rule_id=q; RAISE EXCEPTION 'CHECK не сработал'; EXCEPTION WHEN check_violation THEN RAISE NOTICE 'OK: порог'; END;
 BEGIN UPDATE access_request SET business_justification=' ' WHERE request_id=a; RAISE EXCEPTION 'CHECK не сработал'; EXCEPTION WHEN check_violation THEN RAISE NOTICE 'OK: обоснование'; END;
 BEGIN INSERT INTO approval(stage,decision,request_id,approver_id) VALUES ('Владелец','Отклонено',a,u); RAISE EXCEPTION 'CHECK не сработал'; EXCEPTION WHEN check_violation THEN RAISE NOTICE 'OK: причина отказа'; END;
 BEGIN UPDATE app_user SET full_name=NULL WHERE user_id=u; RAISE EXCEPTION 'NOT NULL не сработал'; EXCEPTION WHEN not_null_violation THEN RAISE NOTICE 'OK: NOT NULL'; END;
 BEGIN DELETE FROM role WHERE role_id=r; RAISE EXCEPTION 'RESTRICT не сработал'; EXCEPTION WHEN foreign_key_violation THEN RAISE NOTICE 'OK: RESTRICT'; END;
END $$;
ROLLBACK;

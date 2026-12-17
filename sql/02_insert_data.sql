-- ПР 7. Выполнять один раз после создания пустой структуры.

BEGIN;

INSERT INTO role (role_id, role_name) OVERRIDING SYSTEM VALUE VALUES
(1, 'Владелец данных'),
(2, 'Разработчик'),
(3, 'Пользователь'),
(4, 'Специалист ИБ'),
(5, 'Администратор');

SELECT setval(pg_get_serial_sequence('role', 'role_id'), 5, true);

INSERT INTO app_user (user_id, login, full_name, department, is_active, role_id) OVERRIDING SYSTEM VALUE VALUES
(1, 'owner_sales', 'Анна Соколова', 'Коммерция', true, 1),
(2, 'owner_supply', 'Иван Волков', 'Логистика', true, 1),
(3, 'dev', 'Олег Миронов', 'ИТ', true, 2),
(4, 'analyst1', 'Мария Орлова', 'Аналитика', true, 3),
(5, 'analyst2', 'Павел Котов', 'Аналитика', true, 3),
(6, 'analyst3', 'Елена Лебедева', 'Маркетинг', true, 3),
(7, 'security', 'Денис Морозов', 'ИБ', true, 4),
(8, 'admin', 'Ирина Белова', 'ИТ', true, 5),
(9, 'former', 'Никита Зайцев', 'Аналитика', false, 3);

SELECT setval(pg_get_serial_sequence('app_user', 'user_id'), 9, true);

INSERT INTO data_mart (mart_id, mart_name, source, schema_name, refresh_frequency, size_bytes, description, purpose, key_metrics, status, is_restricted, owner_id, developer_id) OVERRIDING SYSTEM VALUE VALUES
(1, 'Продажи', 'DWH', 'retail', 'Ежедневно', 1000000, 'Отчёт продаж по магазинам', 'Аналитика ритейла', 'Количество записей', 'Опубликована', false, 1, 3),
(2, 'Остатки', 'DWH', 'retail', 'Ежедневно', 2000000, 'Метаданные: Остатки', 'Аналитика ритейла', 'Количество записей', 'Опубликована', false, 2, 3),
(3, 'Покупатели', 'DWH', 'retail', 'Ежедневно', 3000000, 'Метаданные: Покупатели', 'Аналитика ритейла', 'Количество записей', 'Опубликована', true, 1, 3),
(4, 'Ассортимент', 'DWH', 'retail', 'Ежедневно', 4000000, 'Метаданные: Ассортимент', 'Аналитика ритейла', 'Количество записей', 'Тестирование', false, 1, 3),
(5, 'Поставки', 'DWH', 'retail', 'Ежедневно', 5000000, 'Метаданные: Поставки', 'Аналитика ритейла', 'Количество записей', 'Разработка', false, NULL, 3),
(6, 'Архив продаж', 'DWH', 'retail', 'Ежедневно', 6000000, 'Метаданные: Архив продаж', 'Аналитика ритейла', 'Количество записей', 'Архив', false, 1, 3);

SELECT setval(pg_get_serial_sequence('data_mart', 'mart_id'), 6, true);

INSERT INTO mart_attribute (attribute_id, attribute_name, data_type, description, mart_id) OVERRIDING SYSTEM VALUE VALUES
(1, 'sale_id', 'bigint', 'ID продажи', 1),
(2, 'amount', 'numeric', 'Сумма продажи', 1),
(3, 'stock_qty', 'integer', 'Остаток', 2),
(4, 'customer_id', 'bigint', 'ID покупателя', 3),
(5, 'sku', 'text', 'Код товара', 4),
(6, 'delivery_id', 'bigint', 'ID поставки', 5);

SELECT setval(pg_get_serial_sequence('mart_attribute', 'attribute_id'), 6, true);

INSERT INTO glossary_term (term_id, term_name, definition) OVERRIDING SYSTEM VALUE VALUES
(1, 'Выручка', 'Сумма продаж'),
(2, 'Товарный остаток', 'Количество товара на складе'),
(3, 'Покупатель', 'Клиент сети'),
(4, 'Товар', 'Единица ассортимента');

SELECT setval(pg_get_serial_sequence('glossary_term', 'term_id'), 4, true);

INSERT INTO term_synonym (term_id, synonym) VALUES
(1, 'Оборот'),
(2, 'Запас'),
(3, 'Клиент');

INSERT INTO term_tag (term_id, tag) VALUES
(1, 'Продажи'),
(2, 'Логистика'),
(3, 'Клиенты'),
(4, 'Ассортимент');

INSERT INTO attribute_term (attribute_id, term_id) VALUES
(2, 1),
(3, 2),
(4, 3),
(5, 4);

INSERT INTO related_term (first_term_id, second_term_id) VALUES
(1, 4),
(2, 4);

INSERT INTO dq_rule (rule_id, rule_name, check_type, description, error_threshold, weight, frequency, is_critical, mart_id, attribute_id) OVERRIDING SYSTEM VALUE VALUES
(1, 'Уникальность продажи', 'Уникальность', 'ID без дублей', 0, 3, 'Ежедневно', true, 1, 1),
(2, 'Сумма продажи', 'Диапазон', 'Неотрицательная сумма', 2, 1, 'Ежедневно', false, 1, 2),
(3, 'Остаток', 'Диапазон', 'Неотрицательный остаток', 1, 2, 'Ежедневно', true, 2, 3),
(4, 'ID покупателя', 'Полнота', 'ID заполнен', 0, 1, 'Ежедневно', true, 3, 4),
(5, 'Уникальность покупателя', 'Уникальность', 'Нет дублей', 0, 1, 'Ежедневно', false, 3, 4),
(6, 'Код товара', 'Полнота', 'Код заполнен', 0, 1, 'Ежедневно', false, 4, 5);

SELECT setval(pg_get_serial_sequence('dq_rule', 'rule_id'), 6, true);

INSERT INTO dq_result (result_id, checked_at, checked_count, error_count, error_rate, threshold_snapshot, status, score, rule_id) OVERRIDING SYSTEM VALUE VALUES
(1, '2026-11-11 09:00+00', 100, 0, 0, 0, 'Пройдена', 1, 1),
(2, '2026-11-12 09:00+00', 100, 0, 0, 0, 'Пройдена', 1, 1),
(3, '2026-11-13 09:00+00', 100, 1, 1, 1, 'Пройдена', 1, 2),
(4, '2026-11-14 09:00+00', 100, 3, 3, 2, 'Не пройдена', 0, 2),
(5, '2026-11-15 09:00+00', 100, 0, 0, 1, 'Пройдена', 1, 3),
(6, '2026-11-16 09:00+00', 100, 1, 1, 1, 'Пройдена', 1, 3),
(7, '2026-11-17 09:00+00', 100, 0, 0, 0, 'Пройдена', 1, 4);

SELECT setval(pg_get_serial_sequence('dq_result', 'result_id'), 7, true);

INSERT INTO access_request (request_id, created_at, business_justification, status, requester_id, mart_id) OVERRIDING SYSTEM VALUE VALUES
(1, '2026-11-01 08:00+00', 'Подготовка аналитического отчёта: Продажи', 'Одобрена', 4, 1),
(2, '2026-11-02 08:00+00', 'Подготовка аналитического отчёта: Продажи', 'Одобрена', 5, 1),
(3, '2026-11-03 08:00+00', 'Подготовка аналитического отчёта: Остатки', 'Одобрена', 6, 2),
(4, '2026-11-04 08:00+00', 'Подготовка аналитического отчёта: Покупатели', 'Одобрена', 4, 3),
(5, '2026-11-05 08:00+00', 'Подготовка аналитического отчёта: Покупатели', 'Отклонена', 5, 3),
(6, '2026-11-06 08:00+00', 'Подготовка аналитического отчёта: Продажи', 'Отклонена', 6, 1),
(7, '2026-11-07 08:00+00', 'Подготовка аналитического отчёта: Остатки', 'На согласовании владельцем', 4, 2),
(8, '2026-11-08 08:00+00', 'Подготовка аналитического отчёта: Остатки', 'На согласовании владельцем', 5, 2),
(9, '2026-11-09 08:00+00', 'Подготовка аналитического отчёта: Покупатели', 'На согласовании ИБ', 6, 3),
(10, '2026-11-10 08:00+00', 'Подготовка аналитического отчёта: Покупатели', 'На согласовании владельцем', 5, 3),
(11, '2026-11-11 08:00+00', 'Подготовка аналитического отчёта: Продажи', 'На согласовании владельцем', 4, 1),
(12, '2026-11-12 08:00+00', 'Подготовка аналитического отчёта: Остатки', 'Одобрена', 6, 2);

SELECT setval(pg_get_serial_sequence('access_request', 'request_id'), 12, true);

INSERT INTO approval (approval_id, stage, decision, comment, decided_at, request_id, approver_id) OVERRIDING SYSTEM VALUE VALUES
(1, 'Владелец', 'Одобрено', NULL, '2026-11-01 09:00+00', 1, 1),
(2, 'Владелец', 'Одобрено', NULL, '2026-11-02 09:00+00', 2, 1),
(3, 'Владелец', 'Одобрено', NULL, '2026-11-03 09:00+00', 3, 2),
(4, 'Владелец', 'Одобрено', NULL, '2026-11-04 09:00+00', 4, 1),
(5, 'Специалист ИБ', 'Одобрено', NULL, '2026-11-04 10:00+00', 4, 7),
(6, 'Владелец', 'Одобрено', NULL, '2026-11-05 09:00+00', 5, 1),
(7, 'Специалист ИБ', 'Отклонено', 'Недостаточно обоснована необходимость доступа', '2026-11-05 10:00+00', 5, 7),
(8, 'Владелец', 'Отклонено', 'Недостаточно обоснована необходимость доступа', '2026-11-06 09:00+00', 6, 1),
(9, 'Владелец', 'Одобрено', NULL, '2026-11-09 09:00+00', 9, 1),
(10, 'Владелец', 'Одобрено', NULL, '2026-11-12 09:00+00', 12, 2);

SELECT setval(pg_get_serial_sequence('approval', 'approval_id'), 10, true);

INSERT INTO granted_access (access_id, granted_at, revoked_at, request_id) OVERRIDING SYSTEM VALUE VALUES
(1, '2026-11-01 11:00+00', NULL, 1),
(2, '2026-11-02 11:00+00', '2026-11-09 11:00+00', 2),
(3, '2026-11-03 11:00+00', NULL, 3),
(4, '2026-11-04 11:00+00', NULL, 4);

SELECT setval(pg_get_serial_sequence('granted_access', 'access_id'), 4, true);

INSERT INTO audit_log (audit_id, object_type, object_id, old_value, new_value, changed_at, author_id) OVERRIDING SYSTEM VALUE VALUES
(1, 'DQ-правило', 2, 'Порог: 1%', 'Порог: 2%', '2026-11-14 08:00+00', 1),
(2, 'Витрина', 1, 'Отчёт продаж', 'Отчёт продаж по магазинам', '2026-11-18 08:00+00', 1);

SELECT setval(pg_get_serial_sequence('audit_log', 'audit_id'), 2, true);

INSERT INTO notification (notification_id, content, created_at, is_read, recipient_id) OVERRIDING SYSTEM VALUE VALUES
(1, 'Заявка 1: Одобрена', '2026-11-01 09:00+00', false, 4),
(2, 'Заявка 2: Одобрена', '2026-11-02 09:00+00', true, 5),
(3, 'Заявка 3: Одобрена', '2026-11-03 09:00+00', false, 6),
(4, 'Заявка 4: Одобрена', '2026-11-04 10:00+00', true, 4),
(5, 'Заявка 5: Отклонена', '2026-11-05 10:00+00', false, 5),
(6, 'Заявка 6: Отклонена', '2026-11-06 09:00+00', true, 6),
(7, 'Заявка 12: Одобрена', '2026-11-12 09:00+00', true, 6),
(8, 'Превышен порог: Сумма продажи', '2026-11-14 09:00+00', false, 1),
(9, 'Превышен порог: Сумма продажи', '2026-11-14 09:00+00', false, 3),
(10, 'Изменено бизнес-описание витрины Продажи', '2026-11-18 08:00+00', false, 4);

SELECT setval(pg_get_serial_sequence('notification', 'notification_id'), 10, true);

COMMIT;
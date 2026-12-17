import sys
import time

if __name__ == '__main__':
    started = time.monotonic()
    print('СКД · Загружаю PySide6 и драйвер PostgreSQL…', flush=True)
from datetime import datetime
import psycopg
from PySide6.QtWidgets import (QApplication,QWidget,QLabel,QLineEdit,QVBoxLayout,QHBoxLayout,
    QPushButton,QTableWidget,QTableWidgetItem,QMessageBox,QDialog,QDialogButtonBox,
    QFormLayout,QCompleter,QAbstractItemView,QListWidget,QSplitter)
from PySide6.QtCore import Qt, QTimer
from db import connect,search,verifier

D,O,U,S,A='Разработчик','Владелец данных','Пользователь','Специалист ИБ','Администратор'
pages=[
 ('Каталог','catalog',(D,O,U)),('Поиск','search',(D,O,U)),('Атрибуты','attributes',(D,O,U)),
 ('Владельцы','owners',(D,)),('Правила DQ','rules',(D,O,U)),('Результаты','quality_result',(D,O,U)),
 ('Глоссарий','terms',(D,O,U,S,A)),('Заявки','my_request',(D,O,U,S,A)),
 ('Решения','decisions',(D,O,U,S,A)),('Доступы','my_access',(U,A)),
 ('Уведомления','my_notification',(D,O,U,S,A)),('Отчёт по качеству','quality_report',(O,D)),
 ('Отчёт по заявкам','request_report',(D,O)),('Учётные записи','accounts',(A,)),('Аудит','audit',(A,))]
actions=[
 ('catalog',D,'Сохранить витрину','save_mart','ID витрины?|Название|Источник|Схема|Обновление|Байт?|ID владельца?|Ограниченная (да/нет)'),
 ('catalog',O,'Описание','describe_mart','ID витрины|Описание|Назначение?|Показатели?'),
 ('catalog',O,'Опубликовать','publish','ID витрины'),
 ('catalog',O,'Архивировать','publish','ID витрины'),
 ('attributes',D,'Сохранить атрибут','save_attribute','ID витрины|ID атрибута?|Название|Тип|Описание?'),
 ('rules',D,'Добавить правило','create_dq_rule','ID витрины|Название|Тип|Описание|Частота|Критическое (да/нет)|ID атрибута?'),
 ('rules',D,'Изменить правило','edit_rule','ID правила|Название|Тип|Описание|Частота|Критическое (да/нет)|ID атрибута?'),
 ('rules',O,'Порог и вес','update_dq_rule','ID правила|Порог %|Вес'),
 ('quality_result',D,'Ввести результат','register_dq_result','ID правила|Проверено|Ошибок'),
 ('quality_result',D,'Выполнить на учебных данных','run_sample','ID правила'),
 ('terms',D,'Сохранить термин','save_term','ID термина?|Термин|Определение|Синонимы?|Теги?|Связанные ID?|ID атрибутов?'),
 ('my_request',U,'Подать заявку','submit_request','ID витрины|Обоснование'),
 ('my_request',O,'Решение','decide','ID заявки|Одобрить (да/нет)|Причина отказа?'),
 ('my_request',S,'Решение','decide','ID заявки|Одобрить (да/нет)|Причина отказа?'),
 ('my_access',A,'Регистрация / прекращение','manage_access','ID заявки|Прекратить (да/нет)'),
 ('accounts',A,'Сохранить аккаунт','account','Логин|ФИО|Подразделение|Роль 1–5|Активен (да/нет)|Пароль для нового?'),
 ('my_notification',None,'Прочитано','read','ID уведомления')]
labels=dict(zip('mart_id mart_name rule_id rule_name checked_at checked_count error_count error_rate threshold_snapshot score quality_score status result_id attribute_id attribute_name description weight error_threshold frequency is_critical check_type owner_id developer_id source schema_name refresh_frequency size_bytes purpose key_metrics is_restricted'.split(),
 'Витрина №|Витрина|Правило №|Правило|Дата|Проверено|Ошибок|Ошибки %|Порог на дату %|Оценка|Скоринг|Статус|Результат №|Атрибут №|Атрибут|Описание|Вес|Порог %|Частота|Критическое|Тип|Владелец №|Разработчик №|Источник|Схема|Обновление|Байт|Назначение|Показатели|Ограниченная'.split('|')))
labels.update(dict(zip('user_id login full_name department role_id is_active notification_id content created_at is_read recipient_id request_id business_justification requester_id approval_id stage decision comment decided_at approver_id access_id granted_at revoked_at audit_id object_type object_id old_value new_value changed_at author_id term_id term_name definition synonyms tags related attributes data_type total'.split(),
 '№|Логин|ФИО|Подразделение|Роль №|Активен|№|Сообщение|Создано|Прочитано|Адресат|Заявка №|Обоснование|Заявитель|Решение №|Этап|Решение|Комментарий|Дата|Согласовал|Доступ №|Начало|Прекращение|Запись №|Объект|Номер|Было|Стало|Дата|Автор|Термин №|Термин|Определение|Синонимы|Теги|Связи|Атрибуты|Тип данных|Всего'.split('|'))))

def display(value,name):
    if value is None:
        return 'Недостаточно данных' if name=='quality_score' else '—'
    if isinstance(value,datetime):
        return value.astimezone().strftime('%d.%m.%Y %H:%M:%S')
    if isinstance(value,bool):
        return 'Да' if value else 'Нет'
    if isinstance(value,list):
        return ', '.join(map(str,value))
    if name=='error_rate':
        return f'{value:.4f}'.rstrip('0').rstrip('.')
    return str(value)

# Поля выбранной строки для правки. Создание всегда начинается с пустой формы.
prefill={
    'save_mart':'mart_id mart_name source schema_name refresh_frequency size_bytes owner_id is_restricted',
    'save_attribute':'mart_id attribute_id attribute_name data_type description',
    'edit_rule':'rule_id rule_name check_type description frequency is_critical attribute_id',
    'update_dq_rule':'rule_id error_threshold weight',
    'describe_mart':'mart_id description purpose key_metrics',
    'publish':'mart_id',
    'save_term':'term_id term_name definition synonyms tags related attributes',
    'account':'login full_name department role_id is_active',
    'read':'notification_id','decide':'request_id','manage_access':'request_id',
    'run_sample':'rule_id','register_dq_result':'rule_id'
}

class Choices(QLineEdit):
    """ID или подсказка формата «номер · название» из доступных пользователю записей."""
    def __init__(self,items):
        super().__init__()
        self.options=QCompleter(items,self)
        self.options.setCaseSensitivity(Qt.CaseInsensitive)
        self.options.setFilterMode(Qt.MatchContains)
        self.setCompleter(self.options)
        self.setPlaceholderText('Выберите или введите номер')
        self.options.activated[str].connect(lambda item:self.setText(item.split(' · ')[0]))

    def mousePressEvent(self,event):
        super().mousePressEvent(event)
        self.options.setCompletionPrefix(self.text())
        self.options.complete()

lookups={
    'ID витрины':'select mart_id,mart_name from skd_catalog',
    'ID атрибута':'select attribute_id,attribute_name from skd_attributes',
    'ID владельца':'select user_id,full_name from skd_owners',
    'ID правила':'select rule_id,rule_name from skd_rules',
    'ID заявки':'select request_id,status from skd_my_request',
    'ID термина':'select term_id,term_name from skd_terms',
    'ID уведомления':'select notification_id,content from skd_my_notification'
}

class Form(QDialog):
    def __init__(self,title,fields,parent=None):
        super().__init__(parent)
        self.setWindowTitle(title)
        layout=QFormLayout(self)
        self.inputs=[]
        for field in fields.split('|'):
            lookup=lookups.get(field.rstrip('?'))
            if lookup and parent:
                options=parent.db.execute(lookup+' order by 1').fetchall()
                edit=Choices([f'{k} · {v}' for k,v in options])
            else:
                edit=QLineEdit()
            if field.startswith('Пароль'):
                edit.setEchoMode(QLineEdit.Password)
            layout.addRow(field.rstrip('?')+('' if field.endswith('?') else ' *'),edit)
            self.inputs.append((field,edit))
        layout.addRow(QLabel('* Обязательное поле. Для создания оставьте необязательный ID пустым.' if parent else 'Индивидуальный вход PostgreSQL'))
        if title=='Сохранить термин':
            layout.addRow(QLabel('Списки через запятую. При сохранении списки заменяются.'))
        if title=='Сохранить аккаунт':
            layout.addRow(QLabel('1 Владелец · 2 Разработчик · 3 Пользователь · 4 ИБ · 5 Администратор'))
        buttons=QDialogButtonBox(QDialogButtonBox.Ok|QDialogButtonBox.Cancel)
        buttons.button(QDialogButtonBox.Cancel).setText('Отмена')
        buttons.accepted.connect(self.validate)
        buttons.rejected.connect(self.reject)
        layout.addRow(buttons)

    def validate(self):
        self.values=[]
        for field,edit in self.inputs:
            v=edit.text() if field.startswith('Пароль') else edit.text().strip()
            if isinstance(edit,Choices):
                v=v.split(' · ')[0]
            if not v and not field.endswith('?'):
                return QMessageBox.warning(self,'Заполните поле',field)
            if '(да/нет)' in field:
                if v.lower() not in ('да','нет'):
                    return QMessageBox.warning(self,'Введите да или нет',field)
                v=v.lower()=='да'
            self.values.append(None if v=='' else v)
        self.accept()

class Window(QWidget):
    def __init__(self,db):
        super().__init__()
        self.db=db
        login,self.role=db.execute('select session_user,skd_role()').fetchone()
        if not self.role:
            raise ValueError('Учётная запись неактивна')
        self.setWindowTitle('СКД • Каталог витрин данных')
        self.resize(1320,670)
        layout=QVBoxLayout(self)
        layout.addWidget(QLabel('СКД    /    '+login+'    ·    '+('Администратор системы' if self.role==A else self.role)))
        split=QSplitter()
        layout.addWidget(split,1)
        layout.itemAt(0).widget().setStyleSheet('font-size:16px; font-weight:600; padding:8px;')
        self.nav=QListWidget()
        self.nav.setFixedWidth(205)
        split.addWidget(self.nav)
        pane=QWidget()
        split.addWidget(pane)
        body=QVBoxLayout(pane)
        self.bar=QHBoxLayout()
        body.addLayout(self.bar)
        self.query=QLineEdit()
        self.query.setPlaceholderText('Название, описание, термин, синоним или тег')
        self.query.returnPressed.connect(self.refresh)
        self.bar.addWidget(self.query)
        self.reload=QPushButton('Обновить')
        self.reload.clicked.connect(self.refresh)
        self.bar.addWidget(self.reload)
        self.reset=QPushButton('Снять выбор')
        self.reset.clicked.connect(lambda:self.table.clearSelection())
        self.table=QTableWidget()
        self.table.setEditTriggers(QAbstractItemView.NoEditTriggers)
        self.table.setSelectionBehavior(QAbstractItemView.SelectRows)
        self.table.setSelectionMode(QAbstractItemView.SingleSelection)
        self.table.setAlternatingRowColors(True)
        self.table.setStyleSheet('QHeaderView::section {background:#16465c;color:white;padding:6px;border:0} QTableWidget {gridline-color:#cddde5;}')
        self.nav.setStyleSheet('QListWidget{background:#123343;color:#f5fbff;border:0} QListWidget::item{padding:9px} QListWidget::item:selected{background:#086e74;}')
        body.addWidget(self.table,1)
        body.addWidget(self.reset)
        self.info=QLabel()
        body.addWidget(self.info)
        self.keys=[]
        for title,key,roles in pages:
            if self.role in roles:
                self.nav.addItem(title)
                self.keys.append(key)
        self.nav.currentRowChanged.connect(self.change)
        self.nav.setCurrentRow(0)

    def change(self,index):
        self.key=self.keys[index]
        self.query.setVisible(self.key=='search')
        while self.bar.count()>2:
            self.bar.takeAt(2).widget().deleteLater()
        for key,role,title,proc,fields in actions:
            if key==self.key and role in (None,self.role):
                button=QPushButton(title)
                button.clicked.connect(lambda _,t=title,p=proc,f=fields:self.perform(t,p,f))
                self.bar.addWidget(button)
        self.refresh()

    def perform(self,title,proc,fields):
        try:
            form=Form(title,fields,self)
        except psycopg.Error as e:
            return self.error(e)
        selected=self.table.selectionModel().selectedRows()
        if selected and proc in prefill:
            row=selected[0].row()
            for (_,edit),key in zip(form.inputs,prefill[proc].split()):
                v=self.table.item(row,self.columns.index(key)).text()
                edit.setText('' if v=='—' else v)
        if not form.exec():
            return
        args=form.values
        if proc=='publish':
            archive=title=='Архивировать'
            if archive and QMessageBox.question(self,title,'Перенести витрину в архив?')!=QMessageBox.Yes:
                return
            args.append(archive)
        try:
            if proc=='account' and args[-1]:
                args[-1]=verifier(self.db,args[0],args[-1])
            if proc=='read':
                if not self.db.execute('update skd_my_notification set is_read=true where notification_id=%s',args).rowcount:
                    raise ValueError('Уведомление не найдено')
            else:
                self.db.execute(f"call {proc}({','.join(['%s']*len(args))})",args)
            self.refresh()
        except (psycopg.Error,ValueError) as e:
            self.error(e)

    def error(self,e):
        msg={'42501':'Действие недоступно для вашей роли или объекта','23505':'Запись уже существует','23514':'Проверьте диапазон значений и причину отказа','23503':'Проверьте номера связанных объектов','22P02':'Проверьте формат значений'}.get(getattr(e,'sqlstate',None),str(e).splitlines()[0])
        QMessageBox.warning(self,'Ошибка операции',msg)

    def refresh(self):
        self.table.setRowCount(0)
        self.info.clear()
        try:
            if self.key=='search':
                cur=search(self.db,self.query.text())
            elif self.key=='catalog':
                cur=self.db.execute('select mart_id,mart_name,calculate_quality_score(mart_id) quality_score,status,source,schema_name,refresh_frequency,size_bytes,owner_id,is_restricted,description,purpose,key_metrics,developer_id from skd_catalog order by 1')
            else:
                cur=self.db.execute('select * from skd_'+self.key+' order by 1 desc')
            names=[c.name for c in cur.description]
            self.columns=names
            rows=cur.fetchall()
            self.table.setColumnCount(len(names))
            self.table.setHorizontalHeaderLabels([labels.get(n,n) for n in names])
            self.table.setRowCount(len(rows))
            for i,row in enumerate(rows):
                for j,v in enumerate(row):
                    item=QTableWidgetItem(display(v,names[j]))
                    item.setToolTip(item.text())
                    self.table.setItem(i,j,item)
            self.table.resizeColumnsToContents()
            for j in range(len(names)):
                self.table.setColumnWidth(j,min(420,self.table.columnWidth(j)+12))
            self.info.setText(f'Строк · {len(rows)}'+('     Учебные таблицы demo · без подключения к DWH' if self.key=='quality_result' else ''))
        except psycopg.Error as e:
            self.error(e)

if __name__=='__main__':
    print('СКД · Запускаю графическую оболочку Qt…', flush=True)
    app=QApplication(sys.argv)
    app.setApplicationName('СКД')
    print(f'СКД · Qt запущен ({app.platformName()}). Открываю окно входа…', flush=True)
    app.setStyle('Fusion')
    form=Form('Вход в СКД','Логин|Пароль')
    def show_login():
        form.raise_()
        form.activateWindow()
        form.inputs[0][1].setFocus()
        print(f'СКД · Окно входа открыто через {time.monotonic()-started:.1f} с.', flush=True)

    QTimer.singleShot(0, show_login)
    while form.exec():
        try:
            window=Window(connect(*form.values))
        except (psycopg.Error,ValueError):
            QMessageBox.warning(form,'Ошибка входа','Проверьте логин, пароль, состояние учётной записи и доступность БД')
            continue
        form.inputs[1][1].clear()
        form.values.clear()
        window.show()
        sys.exit(app.exec())

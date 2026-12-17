"""Integration suite for the isolated Compose cluster only."""
import os,sys,platform,time,uuid,hashlib,traceback
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager
import psycopg
from psycopg import sql
from db import connect,search,verifier

out=Path('evidence')
log=(out/'run.log').open('w',buffering=1)
def record(*args):
    print(*args)
    print(*args,file=log)

def key(u):
    return Path('.local',u).read_text().strip()

def login(u):
    return connect(u,key(u))

def value(c,q):
    return c.execute(q).fetchone()[0]

def reject(c,q,state='42501'):
    try:
        c.execute(q)
    except psycopg.Error as e:
        record(c.info.user,q,e.sqlstate)
        assert e.sqlstate==state
        return
    raise AssertionError(q)

users='dev owner_sales analyst1 security admin owner_supply'.split()
@contextmanager
def scenario(label):
    name='case_'+uuid.uuid4().hex
    record('BEGIN',label,name)
    controller.execute('create database '+name+' template skd_baseline')
    os.environ['PGDATABASE']=name
    pool=[]
    try:
        for u in ['postgres']+users:
            pool.append(login(u))
        yield pool
        record('Passed',label)
    finally:
        for c in pool:
            c.close()
        os.environ['PGDATABASE']='postgres'
        controller.execute('drop database '+name)

def snapshot(c,t):
    rows=c.execute('select * from '+t+' order by 1').fetchall()
    result=len(rows),hashlib.sha256(repr(rows).encode()).hexdigest()
    record(t,*result)
    return result

def setup():
    os.environ['PGDATABASE']='skd'
    with login('postgres') as c:
        assert value(c,"select count(*) from role")==5
        for u, in c.execute('select login from app_user where is_active').fetchall():
            assert u in users+['analyst2','analyst3']
            c.execute(sql.SQL('alter role {} password {}').format(sql.Identifier(u),sql.Literal(verifier(c,u,key(u)))))
    os.environ['PGDATABASE']='postgres'
    controller.execute('create database skd_baseline template skd')
    record('Passwords configured, clean template created')

def suite():
    with scenario('demo tables') as (c,d,o,u,s,a,b):
        def check_demo(rule,errors):
            d.execute('call run_sample(%s)',(rule,))
            row=d.execute('select rule_id,checked_count,error_count from skd_quality_result order by result_id desc limit 1').fetchone()
            record('demo',row)
            assert row==(rule,1000,errors)
        for rule,errors in enumerate([0,35,35,1,0,1],1):
            check_demo(rule,errors)
        assert value(d,'select calculate_quality_score(1)')==75
        reject(u,'update demo.sales set amount=0 where row_id=1')
        d.execute('update demo.sales set amount=abs(amount) where row_id<=15')
        check_demo(2,20)
        assert value(d,'select calculate_quality_score(1)')==100
        check_demo(3,35)
        d.execute('update demo.sales set sale_id=2 where row_id=1')
        check_demo(1,1)
        d.execute('update demo.inventory set stock_qty=0 where stock_qty<0')
        check_demo(3,0)
        d.execute('update demo.customers set customer_id=2 where row_id=1')
        check_demo(4,0)
        check_demo(5,1)
        d.execute("update demo.assortment set sku='SKU-1' where row_id=1")
        check_demo(6,0)
    with scenario('Q01-Q14') as (c,*_):
        assert value(c,"select count(*) from pg_tables where schemaname='public'")==16
        record('public tables',16)
        queries=Path('sql/03_queries.sql').read_text().strip().rstrip(';').split(';')
        assert len(queries)==14
        results=[c.execute(q).fetchall() for q in queries]
        for i,rows in enumerate(results,1):
            record(f'Q{i:02}',rows)
        assert sorted(results[0])==[('Остатки','retail'),('Продажи','retail')]
        assert [x[0] for x in results[1]]=='owner_sales owner_supply dev analyst1 analyst2 analyst3 security admin'.split()
        assert results[2]==[('Продажи','amount','Выручка')]
        assert [x[0] for x in results[3]]==[10,11]
        assert results[4]==[(9,'Покупатели')]
        assert [x[0] for x in results[5]]==[1,3,4]
        assert dict(results[6])=={'Одобрена':5,'Отклонена':2,'На согласовании ИБ':1,'На согласовании владельцем':4}
        assert sorted(results[7])==[('Остатки',2),('Продажи',2)]
        assert results[8]==[(4,'Сумма продажи',3,2)]
        assert results[9]==[('Поставки',)]
        assert [x[0] for x in results[10]]==[1,10]
        assert [x[-1] for x in results[11]]==['owner_sales','owner_sales']
        assert [x[1:] for x in results[12]]==[(2,2,75),(1,1,100),(2,1,None),(1,0,None),(0,0,None),(0,0,None)]
        assert [(x[0],x[-1]) for x in results[13]]==[(2,'Прекращён'),(5,'Не зарегистрирован'),(8,'Не зарегистрирован'),(10,'Не зарегистрирован')]
    with scenario('DQ') as (c,d,o,u,s,a,b):
        assert value(d,'select calculate_quality_score(1)')==75
        assert value(d,'select calculate_quality_score(3)') is None
        assert value(d,'select calculate_quality_score(5)') is None
        for q in ['0,0','100,101','1,-1']:
            previous=value(c,'select count(*) from dq_result')
            reject(d,f'call register_dq_result(2,{q})','22023')
            assert previous==value(c,'select count(*) from dq_result')
        for q in ['call register_dq_result(2,1000,20)','call register_dq_result(2,1000,10)','call run_sample(1)','call run_sample(2)','call register_dq_result(2,1000,35)']:
            prev=value(c,'select max(notification_id) from notification')
            d.execute(q)
            row=d.execute('select checked_count,error_count,error_rate,threshold_snapshot,status,score from skd_quality_result order by result_id desc limit 1').fetchone()
            alerts=c.execute('select recipient_id from notification where notification_id>%s order by 1',(prev,)).fetchall()
            score=value(u,'select calculate_quality_score(1)')
            record(q,row,alerts,score)
            if q in ('call run_sample(2)','call register_dq_result(2,1000,35)'):
                assert row==(1000,35,3.5,2,'Не пройдена',0) and alerts==[(1,),(3,)] and score==75
            else:
                assert not alerts and row[-2:]==('Пройдена',1)
                if 'register_dq_result' in q:
                    assert row[2:4]==(2 if ',20)' in q else 1,2)
        old=snapshot(c,'dq_result')
        o.execute("set skd.actor_id='8'")
        for p,w in [(0,1),(100,10)]:
            o.execute(f'call update_dq_rule(1,{p},{w})')
            pair=o.execute('select error_threshold,weight from skd_rules where rule_id=1').fetchone()
            record('boundary',pair)
            assert pair==(p,w)
        reject(o,'call update_dq_rule(1,101,3)','23514')
        assert o.execute('select error_threshold,weight from skd_rules where rule_id=1').fetchone()==(100,10)
        reject(o,'call update_dq_rule(2,0,11)','23514')
        assert snapshot(c,'dq_result')==old
        for q in ["call update_dq_rule(1,1,4)","call describe_mart(1,'Новая версия','Цель','Сумма')"]:
            prev=value(c,'select max(notification_id) from notification')
            o.execute(q)
            row=a.execute('select object_type,author_id,old_value,new_value from skd_audit order by audit_id desc limit 1').fetchone()
            record(q,row)
            assert row[1]==1 and row[2]!=row[3]
            assert value(a,'select changed_at from skd_audit order by audit_id desc limit 1')
            assert o.execute('select error_threshold,weight from skd_rules where rule_id=1').fetchone()==(1,4)
            assert c.execute('select recipient_id from notification where notification_id>%s order by 1',(prev,)).fetchall()==c.execute('select distinct requester_id from granted_access join access_request using(request_id) where mart_id=1 and revoked_at is null order by 1').fetchall()
    with scenario('history and roles') as (c,d,o,u,s,a,b):
        for t,col in [('audit_log','new_value'),('dq_result','score')]:
            before=snapshot(c,t)
            assert before[0]>0
            for actor in [d,o,u,s,a,c]:
                for q in [f'update {t} set {col}=null',f'delete from {t}',f'truncate {t}']:
                    reject(actor,q)
            assert before==snapshot(c,t)
        reject(u,'update data_mart set description=null')
        reject(u,'update dq_rule set weight=1')
        reject(u,'update skd_catalog set description=null')
        reject(u,'delete from skd_quality_result','55000')
        reject(a,"update skd_audit set new_value='x'")
        reject(u,"call run_sample(2)")
        reject(u,'update skd_my_notification set recipient_id=4')
        assert u.execute('update skd_my_notification set is_read=true where recipient_id=1').rowcount==0
        assert value(c,'select count(*) from notification where recipient_id=1 and not is_read')>0
        reject(b,'call update_dq_rule(1,1,4)')
        reject(b,"call describe_mart(1,'x','y','z')")
        reject(d,'call update_dq_rule(1,1,4)')
        reject(u,'call register_dq_result_internal(3,2,1,0)')
        reject(u,'call register_dq_result(3,2,1,0)','42883')
        reject(u,'select calculate_quality_score(5)')
        reject(u,'select * from skd_audit')
        reject(d,"call create_dq_rule(1,'x','x','x','x',false,3)",'22023')
    for m in [1,3]:
        with scenario('access '+str(m)) as (c,d,o,u,s,a,b):
            reject(u,"call submit_request(1,'  ')",'23514')
            reject(u,"call submit_request(4,'тест')")
            u.execute(f"call submit_request({m},'Анализ')")
            i=value(u,'select max(request_id) from skd_my_request')
            reject(o,f"call decide({i},false,' ')","23514")
            reject(a,f'call manage_access({i},false)')
            assert value(u,f'select status from skd_my_request where request_id={i}')=='На согласовании владельцем'
            assert not value(a,f'select count(*) from skd_my_access where request_id={i}')
            def approve(_):
                with login('owner_sales') as actor:
                    try:
                        actor.execute(f'call decide({i},true,null)')
                        return '00000'
                    except psycopg.Error as e:
                        return e.sqlstate
            with ThreadPoolExecutor(2) as pool:
                results=sorted(pool.map(approve,range(2)))
                record('concurrent',results)
                assert results==['00000','42501']
            status=f'select status from skd_my_request where request_id={i}'
            if m==3:
                assert value(u,status)=='На согласовании ИБ'
                reject(a,f'call manage_access({i},false)')
                s.execute(f'call decide({i},true,null)')
            a.execute(f'call manage_access({i},false)')
            assert value(u,status)=='Одобрена'
            assert value(u,f'select count(*) from skd_decisions where request_id={i}')==(2 if m==3 else 1)
            assert value(u,f"select count(*) from skd_my_notification where content='Заявка {i} Одобрена'")==1
            assert value(u,f'select count(*) from skd_my_access where request_id={i} and revoked_at is null')==1
            reject(a,f'call manage_access({i},false)','23505')
            a.execute(f'call manage_access({i},true)')
            assert value(u,f'select revoked_at from skd_my_access where request_id={i}')
            record(i,value(u,status),value(u,'select content from skd_my_notification order by 1 desc limit 1'))
    with scenario('rollback') as (c,d,o,u,s,a,b):
        tables=['access_request','approval','notification']
        before=[snapshot(c,t) for t in tables]
        c.execute("""create function fail() returns trigger language plpgsql as $$begin raise exception 'test';end$$;
        create trigger fault before insert on notification for each row execute function fail()""")
        dq=[snapshot(c,t) for t in ['dq_result','notification']]
        reject(d,'call register_dq_result(2,1000,35)','P0001')
        assert dq==[snapshot(c,t) for t in ['dq_result','notification']]
        reject(o,'call decide(11,true,null)','P0001')
        assert before==[snapshot(c,t) for t in tables]
        c.execute('drop trigger fault on notification')
        o.execute("call decide(11,false,'Нет оснований')")
        assert value(u,'select status from skd_my_request where request_id=11')=='Отклонена'
        assert value(u,"select comment from skd_decisions where request_id=11")=='Нет оснований'
        assert value(u,"select count(*) from skd_my_notification where content='Заявка 11 Отклонена Нет оснований'")==1
    with scenario('catalog') as (c,d,o,u,s,a,b):
        reject(c,"insert into app_user(login,full_name,department,role_id) values('analyst1','a','b',3)",'23505')
        reject(c,"insert into mart_attribute(attribute_name,data_type,mart_id) values('x','int',-1)",'23503')
        reject(c,"insert into data_mart(mart_name,source,schema_name,refresh_frequency,developer_id) values(null,'x','y','z',3)",'23502')
        reject(c,'update dq_rule set weight=11 where rule_id=1','23514')
        reject(o,'call publish(5,false)','P0001')
        d.execute("call save_mart(null,'Тестовая витрина','DWH','retail','ежедневно',20,1,false)")
        i=value(d,'select max(mart_id) from skd_catalog')
        assert value(d,f'select status from skd_catalog where mart_id={i}')=='Разработка'
        d.execute(f"call save_mart({i},'Тестовая витрина','DWH2','retail','день',20,1,false)")
        assert d.execute(f"select source,owner_id from skd_catalog where mart_id={i}").fetchone()==('DWH2',1)
        reject(o,f'call publish({i},false)','P0001')
        d.execute(f"call save_attribute({i},null,'price','numeric','Цена')")
        d.execute(f"call create_dq_rule({i},'Цена','Диапазон','Цена >=0','день',false,null)")
        o.execute(f"call describe_mart({i},'Описание','Цель','Цена')")
        o.execute(f'call publish({i},false)')
        assert value(u,f'select description from skd_catalog where mart_id={i}')=='Описание'
        o.execute(f'call publish({i},true)')
        assert not value(u,f'select count(*) from skd_catalog where mart_id={i}')
        d.execute("call save_term(null,'TC_Термин','Определение','Тестсиноним','Тесттег','1','2')")
        for term in ['Продажи','amount','Выручка','Оборот','Тесттег','Тестсиноним','Сумма продажи']:
            rows=search(u,term).fetchall()
            record(term,rows)
            assert any(r[0]==1 for r in rows)
        assert value(u,"select count(*) from skd_terms where term_name='TC_Термин' and related=array[1] and attributes=array[2]")==1
        for actor in [o,d]:
            for v in ['skd_quality_report','skd_request_report']:
                scope='owner_id=1' if actor is o else 'developer_id=3'
                if v=='skd_request_report':
                    expected=c.execute(f'select mart_id,status,count(*) from access_request where mart_id in (select mart_id from data_mart where {scope}) group by 1,2').fetchall()
                else:
                    expected=c.execute(f'select mart_id,mart_name,calculate_quality_score_internal(mart_id) from data_mart where {scope}').fetchall()
                assert sorted(actor.execute('select * from '+v).fetchall())==sorted(expected)
        d.execute("call create_dq_rule(1,'TC_RULE','Полнота','описание','ежедневно',false,null)")
        assert d.execute("select error_threshold,weight from skd_rules where rule_name='TC_RULE'").fetchone()==(0,1)
        assert not search(u,'Поставки').fetchall()
        assert not search(u,'Архив продаж').fetchall()
        assert value(d,'select calculate_quality_score(1)') is None
        reject(u,'call update_dq_rule(1,1,4)')
        assert value(c,'select weight from dq_rule where rule_id=1')==3
        reject(o,'call update_dq_rule(3,2,4)')
        assert value(a,'select author_id from skd_audit where audit_id=1')
        for v in ['skd_my_request','skd_my_access','skd_my_notification']:
            record(v,value(u,'select count(*) from '+v))
    with scenario('accounts') as (c,d,o,u,s,a,b):
        assert not value(a,"select rolsuper or rolcreaterole from pg_roles where rolname=session_user")
        name='test_'+uuid.uuid4().hex[:12]
        pw=uuid.uuid4().hex
        for role,active in [(3,True),(4,True),(4,False)]:
            a.execute('call account(%s,%s,%s,%s,%s,%s)',(name,'Тест','ИТ',str(role),active,verifier(a,name,pw)))
            assert value(c,f"select rolcanlogin from pg_roles where rolname='{name}'")==active
            assert value(c,f"select count(*) from pg_auth_members join pg_roles on roleid=pg_roles.oid where member='{name}'::regrole and rolname like 'skd_%'")==1
            if active:
                with connect(name,pw) as account:
                    assert value(account,'select skd_role()')=={3:'Пользователь',4:'Специалист ИБ'}[role]
                    assert value(account,"select pg_has_role(session_user,'"+{3:'skd_user',4:'skd_security'}[role]+"','member')")
        for who,password in [(name,pw),('analyst1','bad'),('former','bad')]:
            try:
                connect(who,password)
            except psycopg.OperationalError as e:
                record('Login rejected',who,e.sqlstate,str(e).splitlines()[0])
            else:
                raise AssertionError(who)
        c.execute('drop role '+name)
    with scenario('performance') as (c,d,o,u,s,a,b):
        c.execute("""insert into data_mart(mart_name,source,schema_name,refresh_frequency,status,owner_id,developer_id)
         select 'PERF_'||lpad(i::text,4,'0'),'DWH','retail','день','Опубликована',1,3 from generate_series(1,1000-(select count(*) from data_mart)) i""")
        assert value(c,'select count(*) from data_mart')==1000
        c.execute('analyze data_mart')
        for i in range(1,11):
            q=f'PERF_{i:04d}'
            start=time.perf_counter()
            rows=search(u,q).fetchall()
            duration=time.perf_counter()-start
            record(q,len(rows),duration)
            assert len(rows)==1 and duration<=2

def gui():
    from PySide6 import __version__
    from PySide6.QtWidgets import QApplication,QPushButton,QMessageBox
    from PySide6.QtCore import QTimer
    from app import Window,Form
    app=QApplication([])
    record('PySide6',__version__,app.platformName())
    errors=[]
    refusals=[]
    answers=[]
    def dismiss():
        box=app.activeModalWidget()
        if isinstance(box,QMessageBox):
            if answers:
                box.button(answers.pop(0)).click()
                return
            assert box.grab().save(str(out/('refusal_'+str(len(refusals))+'.png')))
            refusals.append(box.text())
            errors.append(box.text())
            record('GUI error',box.text())
            box.reject()
    timer=QTimer()
    timer.timeout.connect(dismiss)
    timer.start(100)
    def click(window,index,values,negative=False):
        def fill():
            form=app.activeModalWidget()
            for (_,edit),v in zip(form.inputs,values):
                edit.setText(v)
            form.validate()
        QTimer.singleShot(50,fill)
        window.bar.itemAt(index).widget().click()
        app.processEvents()
        if negative:
            assert len(errors)==1
            errors.clear()
        assert not errors,errors
    def shot(w,key):
        app.processEvents()
        assert w.grab().save(str(out/(key+'.png')))
        record(key,w.info.text())
    with scenario('GUI') as extra:
        c,d,o,u,s,a,b=extra
        for db in [u,s,a,o,d]:
            loginform=Form('Вход в СКД','Логин|Пароль')
            loginform.inputs[0][1].setText(db.info.user)
            loginform.inputs[1][1].setText(key(db.info.user))
            QTimer.singleShot(30,loginform.validate)
            assert loginform.exec()
            # Проверка тем же индивидуальным соединением, которое создаёт форма.
            actual=connect(*loginform.values)
            extra.append(actual)
            loginform.values.clear()
            loginform.inputs[1][1].clear()
            w=Window(actual)
            if db is d:
                w.nav.setCurrentRow(w.keys.index('quality_result'))
                w.table.selectRow(0)
                assert w.table.selectionModel().selectedRows()
                w.reset.click()
                assert not w.table.selectionModel().selectedRows()
            record('GUI login',actual.info.user,w.role)
            if db is u:
                assert w.role=='Пользователь' and 'catalog' in w.keys
            w.show()
            for i,keyname in enumerate(w.keys):
                w.nav.setCurrentRow(i)
                app.processEvents()
                if db is u and keyname in ('catalog','rules','quality_result'):
                    assert w.bar.count()==2 and not w.table.editTriggers()
                    shot(w,'user_'+keyname)
            assert not errors,errors
            if db is a:
                shot(w,'audit')
                assert w.bar.count()==2 and any(w.table.item(i,0).text()=='1' for i in range(w.table.rowCount()))
            if db is o:
                w.nav.setCurrentRow(w.keys.index('catalog'))
                previous=value(c,'select description from data_mart where mart_id=2')
                click(w,2,['2','Запрещено','Цель','Чек'],True)
                assert previous==value(c,'select description from data_mart where mart_id=2')
                click(w,3,['5'],True)
                click(w,3,['4'])
                for answer,status in [(QMessageBox.No,'Опубликована'),(QMessageBox.Yes,'Архив')]:
                    answers.append(answer)
                    click(w,4,['4'])
                    assert value(c,'select status from data_mart where mart_id=4')==status
                    record('archive',status)
                click(w,2,['1','Описание через GUI','Цель','Средний чек'])
                assert value(c,"select author_id=1 and changed_at is not null and old_value<>new_value and new_value like '%Описание через GUI%' from audit_log order by audit_id desc limit 1")
                assert value(c,"select count(*) from notification where content='Изменено описание: Продажи' and recipient_id=4")>0
                w.nav.setCurrentRow(w.keys.index('request_report'))
                shot(w,'report')
            if db is u:
                assert 'audit' not in w.keys
                w.nav.setCurrentRow(w.keys.index('my_request'))
                click(w,2,['4','Проверка'],True)
                w.nav.setCurrentRow(w.keys.index('my_notification'))
                click(w,2,['1'])
                assert value(c,'select is_read from notification where notification_id=1')
                assert not value(u,'select count(*) from skd_my_notification where recipient_id<>skd_actor()')
                assert not value(u,'select count(*) from skd_my_request where requester_id<>skd_actor()')
                assert not value(u,'select count(*) from skd_my_access where request_id not in(select request_id from skd_my_request)')
                w.nav.setCurrentRow(w.keys.index('catalog'))
                assert any(w.table.item(i,2).text()=='Недостаточно данных' for i in range(w.table.rowCount()))
            if db is d:
                w.nav.setCurrentRow(w.keys.index('quality_result'))
                for idx,args in [(2,['2','1000','35']),(3,['2'])]:
                    old=value(c,'select max(result_id) from dq_result')
                    click(w,idx,args)
                    row=[w.table.item(0,j).text() for j in range(9)]
                    record('GUI',row)
                    assert int(row[0])>old and row[2:]==['1000','35','3.5','2','Не пройдена','0','2']
                    assert value(c,f'select count(*) from dq_result where result_id={row[0]}')==1
                    shot(w,'manual' if idx==2 else 'sample')
                w.nav.setCurrentRow(w.keys.index('catalog'))
                assert float(w.table.item(0,2).text())==75
                shot(w,'score')
                for actor in (d,o):
                    notices=Window(actor)
                    notices.show()
                    notices.nav.setCurrentRow(notices.keys.index('my_notification'))
                    notices.reload.click()
                    assert 'результат '+row[0]+',' in notices.table.item(0,1).text()
                    shot(notices,actor.info.user)
                    click(notices,2,[notices.table.item(0,0).text()])
                    assert notices.table.item(0,3).text()=='Да'
                    notices.close()
            w.close()
            actual.close()

    for mart in [1,3]:
        with scenario('GUI access '+str(mart)) as (c,d,o,u,s,a,b):
            def screen(actor,key):
                w=Window(actor)
                w.show()
                w.nav.setCurrentRow(w.keys.index(key))
                app.processEvents()
                return w
            user=screen(u,'my_request')
            click(user,2,[str(mart),'Анализ'])
            number=user.table.item(0,0).text()
            owner=screen(o,'my_request')
            click(owner,2,[number,'нет',''],True)
            click(owner,2,[number,'да',''])
            admin=screen(a,'my_access')
            if mart==3:
                click(admin,2,[number,'нет'],True)
                sec=screen(s,'my_request')
                shot(sec,'security_queue')
                click(sec,2,[number,'да',''])
                sec.close()
            click(admin,2,[number,'нет'])
            user.reload.click()
            assert user.table.item(0,3).text()=='Одобрена'
            user.nav.setCurrentRow(user.keys.index('my_access'))
            assert user.table.item(0,3).text()==number
            shot(user,'access_'+str(mart))
            for w in [user,owner,admin]:
                w.close()

if __name__=='__main__':
    assert os.getenv('PGHOST')=='db' and sys.flags.optimize==0
    os.environ['PGDATABASE']='postgres'
    with login('postgres') as controller:
        try:
            record(sys.argv,platform.platform(),sys.version,psycopg.__version__,value(controller,'select version()'),value(controller,'select now()'))
            if '--setup' in sys.argv:
                setup()
            else:
                suite()
                if '--server' not in sys.argv:
                    gui()
        except Exception:
            traceback.print_exc(file=log)
            raise

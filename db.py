import os
import psycopg

def connect(user, password):
    return psycopg.connect(host=os.getenv('PGHOST','127.0.0.1'),
        port=os.getenv('PGPORT','55432'),dbname=os.getenv('PGDATABASE','skd'),
        user=user,password=password,autocommit=True,connect_timeout=5)

def search(connection, text):
    return connection.execute("select * from search_catalog(%s) order by 1,3",(text,))

def verifier(connection, login, password):
    return connection.pgconn.encrypt_password(password.encode(),login.encode(),b'scram-sha-256').decode()

#!/usr/bin/env python3
"""
Script auxiliar para verificar la conectividad y el ciclo de persistencia en RDS MySQL.
Permite insertar un registro antes de destruir la instancia y comprobar su preservación
después de restaurar desde el snapshot final.
"""
import os
import subprocess
import sys

try:
    import pymysql
except ImportError:
    print("[-] Módulo pymysql no encontrado. Instálelo ejecutando: pip3 install pymysql")
    sys.exit(1)

PASS_CACHE_FILE = ".rds_last_password"


def get_terraform_output(name):
    # Obtiene el valor en texto plano de un output de Terraform
    for cmd in ["terraform", "/opt/homebrew/bin/terraform", "tofu"]:
        try:
            return subprocess.check_output(
                [cmd, "output", "-raw", name],
                stderr=subprocess.DEVNULL
            ).decode().strip()
        except Exception:
            continue
    raise RuntimeError(f"No se pudo recuperar el output '{name}'.")


def connect_with_fallback(endpoint, tf_password):
    # Intenta conectar con la contraseña actual del estado o con la preservada en el snapshot
    candidates = [tf_password]
    if os.path.exists(PASS_CACHE_FILE):
        with open(PASS_CACHE_FILE, "r", encoding="utf-8") as f:
            cached = f.read().strip()
            if cached and cached not in candidates:
                candidates.append(cached)

    last_err = None
    for pwd in candidates:
        try:
            conn = pymysql.connect(
                host=endpoint,
                user="adminuser",
                password=pwd,
                database="appdb",
                port=3306,
                connect_timeout=10
            )
            with open(PASS_CACHE_FILE, "w", encoding="utf-8") as f:
                f.write(pwd)
            return conn, pwd
        except Exception as exc:
            last_err = exc
    raise last_err


def main():
    print("=" * 64)
    print("  VERIFICACIÓN DE CONECTIVIDAD Y PERSISTENCIA EN RDS MYSQL 8.0")
    print("=" * 64)

    endpoint = get_terraform_output("rds_address")
    tf_password = get_terraform_output("db_password")
    prefijo = get_terraform_output("prefijo_recursos")

    print(f"[*] Prefijo   : {prefijo}")
    print(f"[*] Host RDS  : {endpoint}")
    print(f"[*] Puerto    : 3306")
    print(f"[*] Usuario   : adminuser")
    print(f"[*] Base Datos: appdb")
    print("[*] Estableciendo conexión...")

    try:
        conn, active_password = connect_with_fallback(endpoint, tf_password)
        print(f"[+] Conexión establecida exitosamente (Password activa: {active_password}).\n")

        with conn.cursor() as cursor:
            cursor.execute("""
                CREATE TABLE IF NOT EXISTS persistencia_rds (
                    id INT AUTO_INCREMENT PRIMARY KEY,
                    ambiente VARCHAR(20),
                    prefijo VARCHAR(60),
                    estado VARCHAR(80),
                    fecha_registro TIMESTAMP DEFAULT CURRENT_TIMESTAMP
                );
            """)

            cursor.execute("SELECT id, ambiente, prefijo, estado, fecha_registro FROM persistencia_rds;")
            rows = cursor.fetchall()

            if not rows:
                print("[*] Tabla vacía. Insertando registro inicial para prueba de persistencia...")
                cursor.execute("""
                    INSERT INTO persistencia_rds (ambiente, prefijo, estado)
                    VALUES ('DEV', %s, 'Registro persistente previo a destroy');
                """, (prefijo,))
                conn.commit()
                cursor.execute("SELECT id, ambiente, prefijo, estado, fecha_registro FROM persistencia_rds;")
                rows = cursor.fetchall()
            else:
                print("[+] Registro previo detectado en la base de datos (Persistencia confirmada):")

            print("\nCONSULTA SQL: SELECT * FROM persistencia_rds;")
            print("-" * 78)
            print(f"| {'ID':<2} | {'AMBIENTE':<8} | {'PREFIJO':<22} | {'ESTADO':<35} |")
            print("-" * 78)
            for r in rows:
                print(f"| {r[0]:<2} | {r[1]:<8} | {r[2]:<22} | {r[3]:<35} |")
            print("-" * 78)
            print(f"[+] Total de registros almacenados: {len(rows)}")

        conn.close()
    except Exception as exc:
        print(f"[-] Error de conexión a RDS MySQL: {exc}")
        sys.exit(1)


if __name__ == "__main__":
    main()

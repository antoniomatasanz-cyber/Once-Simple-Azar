import json
import re
from datetime import datetime, timedelta
import urllib.request
from bs4 import BeautifulSoup

ARCHIVO_JSON = "historial_once.json"
URL_OFICIAL = "https://juegosonce.es"

def obtener_ultimo_sorteo():
    headers = {
        "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36"
    }
    req = urllib.request.Request(URL_OFICIAL, headers=headers)
    
    try:
        with urllib.request.urlopen(req, timeout=15) as response:
            html = response.read().decode("utf-8")
            soup = BeautifulSoup(html, "html.parser")
            texto = soup.get_text(" ", strip=True)
            coincidencia = re.search(r"Número premiado\s*(?:R\s*R\s*)?(\d{5})", texto)
            if coincidencia:
                return coincidencia.group(1)
    except Exception as e:
        print(f"Error al conectar con JuegosONCE: {e}")
    return None

def actualizar_base_datos():
    numero = obtener_ultimo_sorteo()
    if not numero:
        print("No se pudo extraer un número nuevo hoy.")
        return

    try:
        with open(ARCHIVO_JSON, "r", encoding="utf-8") as f:
            datos = json.load(f)
    except FileNotFoundError:
        datos = []

    hoy = datetime.now().strftime("%Y-%m-%d")

    if not any(d["fecha"] == hoy and d["numero"] == numero for d in datos):
        datos.insert(0, {"fecha": hoy, "numero": numero})
        print(f"Añadido sorteo {hoy}: {numero}")

    limite = (datetime.now() - timedelta(days=95)).strftime("%Y-%m-%d")
    datos = [d for d in datos if d["fecha"] >= limite]

    with open(ARCHIVO_JSON, "w", encoding="utf-8") as f:
        json.dump(datos, f, indent=2, ensure_ascii=False)

if __name__ == "__main__":
    actualizar_base_datos()

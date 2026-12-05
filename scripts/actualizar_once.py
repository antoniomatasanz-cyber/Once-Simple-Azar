import json
import re
import urllib.request
from datetime import datetime, timedelta
from urllib.parse import urlparse

from bs4 import BeautifulSoup


ARCHIVO_JSON = "historial_once.json"
URL_RESULTADOS = "https://www.juegosonce.es/resultados-ultimos-sorteos-once"
PRODUCTOS = {
    "ORD": "Cupón Diario",
    "VIE": "Cuponazo",
    "DOM": "Sueldazo Fin de Semana",
}
MESES = {
    "enero": 1,
    "febrero": 2,
    "marzo": 3,
    "abril": 4,
    "mayo": 5,
    "junio": 6,
    "julio": 7,
    "agosto": 8,
    "septiembre": 9,
    "octubre": 10,
    "noviembre": 11,
    "diciembre": 12,
}


def fecha_desde_enlace(enlace):
    ruta = urlparse(enlace).path
    coincidencia = re.search(r"-(\d{2})-([a-z]+)-(\d{4})$", ruta)
    if not coincidencia:
        raise ValueError(f"No se reconoce la fecha del enlace: {enlace}")

    dia, mes_nombre, anio = coincidencia.groups()
    mes = MESES.get(mes_nombre)
    if mes is None:
        raise ValueError(f"Mes no reconocido en el enlace: {enlace}")
    return datetime(int(anio), mes, int(dia)).date().isoformat()


def parsear_resultados(html):
    soup = BeautifulSoup(html, "html.parser")
    resultados = []

    for codigo, tipo in PRODUCTOS.items():
        tarjeta = soup.select_one(f".detresult > div.{codigo}")
        if tarjeta is None:
            continue

        numero = tarjeta.select_one(".num")
        serie = tarjeta.select_one(".sequence")
        enlace = tarjeta.select_one('.detalle_compra a[href*="resultados-"]')
        numero_texto = numero.get_text(strip=True) if numero else ""
        serie_texto = serie.get_text(strip=True) if serie else ""
        if (
            not re.fullmatch(r"\d{5}", numero_texto)
            or not re.fullmatch(r"\d{3}", serie_texto)
            or enlace is None
        ):
            raise ValueError(f"Resultado incompleto para {tipo}")

        resultados.append(
            {
                "fecha": fecha_desde_enlace(enlace["href"]),
                "tipo": tipo,
                "numero": numero_texto,
                "serie": serie_texto,
            }
        )

    if not resultados:
        raise ValueError("No se encontraron resultados de sorteos en la página")
    return resultados


def obtener_ultimos_sorteos():
    solicitud = urllib.request.Request(
        URL_RESULTADOS,
        headers={"User-Agent": "Mozilla/5.0"},
    )
    with urllib.request.urlopen(solicitud, timeout=15) as respuesta:
        html = respuesta.read().decode("utf-8")
    return parsear_resultados(html)


def actualizar_base_datos():
    nuevos_sorteos = obtener_ultimos_sorteos()

    try:
        with open(ARCHIVO_JSON, "r", encoding="utf-8") as archivo:
            datos = json.load(archivo)
    except FileNotFoundError:
        datos = []

    sorteos_por_fecha = {}
    for sorteo in datos:
        sorteo.setdefault("tipo", "Cupón Diario")
        sorteos_por_fecha[(sorteo["fecha"], sorteo["tipo"])] = sorteo

    for sorteo in nuevos_sorteos:
        sorteos_por_fecha[(sorteo["fecha"], sorteo["tipo"])] = sorteo
        print(
            f"Actualizado {sorteo['tipo']} del {sorteo['fecha']}: "
            f"{sorteo['numero']} serie {sorteo['serie']}"
        )

    fecha_limite = (datetime.now() - timedelta(days=95)).date().isoformat()
    datos_actualizados = [
        sorteo
        for sorteo in sorteos_por_fecha.values()
        if sorteo["fecha"] >= fecha_limite
    ]
    datos_actualizados.sort(
        key=lambda sorteo: (sorteo["fecha"], sorteo["tipo"]),
        reverse=True,
    )

    with open(ARCHIVO_JSON, "w", encoding="utf-8") as archivo:
        json.dump(datos_actualizados, archivo, indent=2, ensure_ascii=False)


if __name__ == "__main__":
    actualizar_base_datos()

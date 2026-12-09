import json
import re
import urllib.request
from datetime import date, datetime, timedelta
from urllib.parse import urlencode, urlparse

from bs4 import BeautifulSoup


ARCHIVO_JSON = "historial_once.json"
URL_RESULTADOS = "https://www.juegosonce.es/resultados-ultimos-sorteos-once"
URL_RESULTADOS_BACKUP = "https://www.resultados-loterias.com/once/"
URL_HISTORICO = "https://www.juegosonce.es/historico-resultados-cupones-once"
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
    urls = [URL_RESULTADOS, URL_RESULTADOS_BACKUP]
    ultimo_error = None
    for url in urls:
        try:
            solicitud = urllib.request.Request(
                url,
                headers={"User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64)"},
            )
            with urllib.request.urlopen(solicitud, timeout=15) as respuesta:
                html = respuesta.read().decode("utf-8")
            return parsear_resultados(html)
        except Exception as e:
            ultimo_error = e
            continue
    raise ValueError(f"No se pudieron obtener los últimos sorteos de ninguna fuente: {ultimo_error}")


def parsear_resultados_mes(html, anio, mes):
    soup = BeautifulSoup(html, "html.parser")
    resultados = []
    patron_fecha = re.compile(
        r"\b(?:lunes|martes|miércoles|jueves|viernes|sábado|domingo)"
        r"\s+(\d{1,2})\s+de\s+([a-záéíóú]+)\b",
        re.IGNORECASE,
    )

    for codigo, tipo in PRODUCTOS.items():
        for tarjeta in soup.select(f".detresult > div.{codigo}"):
            numero = tarjeta.select_one(".num")
            serie = tarjeta.select_one(".sequence")
            texto = tarjeta.get_text(" ", strip=True)
            coincidencia = patron_fecha.search(texto)
            numero_texto = numero.get_text(strip=True) if numero else ""
            serie_texto = serie.get_text(strip=True) if serie else ""
            if (
                not re.fullmatch(r"\d{5}", numero_texto)
                or not re.fullmatch(r"\d{3}", serie_texto)
                or coincidencia is None
            ):
                raise ValueError(f"Resultado mensual incompleto para {tipo}")

            dia, mes_nombre = coincidencia.groups()
            if MESES.get(mes_nombre.lower()) != mes:
                raise ValueError(f"Fecha no válida para {tipo}: {texto}")

            resultados.append(
                {
                    "fecha": date(anio, mes, int(dia)).isoformat(),
                    "tipo": tipo,
                    "numero": numero_texto,
                    "serie": serie_texto,
                }
            )

    if not resultados:
        raise ValueError(f"No se encontraron sorteos para {mes:02d}/{anio}")
    return sorted(
        resultados,
        key=lambda sorteo: (sorteo["fecha"], sorteo["tipo"]),
        reverse=True,
    )


def obtener_resultados_mes(anio, mes):
    parametros = urlencode({"mes": mes, "anio": anio})
    solicitud = urllib.request.Request(
        f"{URL_HISTORICO}?{parametros}",
        headers={"User-Agent": "Mozilla/5.0"},
    )
    with urllib.request.urlopen(solicitud, timeout=15) as respuesta:
        html = respuesta.read().decode("utf-8")
    return parsear_resultados_mes(html, anio, mes)


def obtener_sorteos_en_rango(fecha_inicio, fecha_fin):
    if fecha_inicio > fecha_fin:
        raise ValueError("La fecha inicial no puede ser posterior a la final")

    resultados = []
    anio, mes = fecha_inicio.year, fecha_inicio.month
    while (anio, mes) <= (fecha_fin.year, fecha_fin.month):
        for sorteo in obtener_resultados_mes(anio, mes):
            fecha_sorteo = date.fromisoformat(sorteo["fecha"])
            if fecha_inicio <= fecha_sorteo <= fecha_fin:
                resultados.append(sorteo)
        if mes == 12:
            anio, mes = anio + 1, 1
        else:
            mes += 1

    return sorted(
        resultados,
        key=lambda sorteo: (sorteo["fecha"], sorteo["tipo"]),
        reverse=True,
    )


def actualizar_base_datos():
    fecha_hasta = datetime.now().date()
    fecha_limite = fecha_hasta - timedelta(days=95)
    nuevos_sorteos = obtener_sorteos_en_rango(fecha_limite, fecha_hasta)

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

    fecha_limite_texto = fecha_limite.isoformat()
    fecha_hasta_texto = fecha_hasta.isoformat()
    datos_actualizados = [
        sorteo
        for sorteo in sorteos_por_fecha.values()
        if fecha_limite_texto <= sorteo["fecha"] <= fecha_hasta_texto
    ]
    datos_actualizados.sort(
        key=lambda sorteo: (sorteo["fecha"], sorteo["tipo"]),
        reverse=True,
    )

    with open(ARCHIVO_JSON, "w", encoding="utf-8") as archivo:
        json.dump(datos_actualizados, archivo, indent=2, ensure_ascii=False)


if __name__ == "__main__":
    actualizar_base_datos()

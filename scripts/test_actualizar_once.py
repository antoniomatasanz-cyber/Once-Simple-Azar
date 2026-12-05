import unittest

from actualizar_once import parsear_resultados


class ParsearResultadosTests(unittest.TestCase):
    def test_parsea_diario_cuponazo_y_sueldazo(self):
        html = """
        <div class="detresult">
          <div class="ORD">
            <span class="num">37059</span>
            <span class="sequence">047</span>
            <div class="detalle_compra">
              <a href="resultados-cupon-diario-03-diciembre-2026">Detalle</a>
            </div>
          </div>
          <div class="VIE">
            <span class="num">42289</span>
            <span class="sequence">128</span>
            <div class="detalle_compra">
              <a href="resultados-cuponazo-04-diciembre-2026">Detalle</a>
            </div>
          </div>
          <div class="DOM">
            <span class="num">94343</span>
            <span class="sequence">050</span>
            <div class="detalle_compra">
              <a href="resultados-sueldazo-fin-de-semana-29-noviembre-2026">
                Detalle
              </a>
            </div>
          </div>
        </div>
        """

        self.assertEqual(
            parsear_resultados(html),
            [
                {
                    "fecha": "2026-12-03",
                    "tipo": "Cupón Diario",
                    "numero": "37059",
                    "serie": "047",
                },
                {
                    "fecha": "2026-12-04",
                    "tipo": "Cuponazo",
                    "numero": "42289",
                    "serie": "128",
                },
                {
                    "fecha": "2026-11-29",
                    "tipo": "Sueldazo Fin de Semana",
                    "numero": "94343",
                    "serie": "050",
                },
            ],
        )

    def test_rechaza_pagina_sin_sorteos(self):
        with self.assertRaisesRegex(ValueError, "No se encontraron resultados"):
            parsear_resultados("<html><body>Sin resultados</body></html>")


if __name__ == "__main__":
    unittest.main()

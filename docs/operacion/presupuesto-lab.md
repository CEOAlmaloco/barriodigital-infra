# Presupuesto del laboratorio

El crédito del Learner Lab es de 50 USD. Umbral de aviso: **40 USD gastados (80 %)**.

## Revisión semanal

1. Cada lunes, quien tenga la sesión abierta anota el saldo que muestra el panel del laboratorio en `docs/evidencias/presupuesto.md` (fecha, saldo, gasto de la semana).
2. Si el gasto acumulado supera 40 USD, avisa al equipo en el canal del proyecto el mismo día y se detienen las instancias que no se usan.
3. Al terminar cada sesión se detienen las EC2 y no quedan balanceadores ni recursos con cobro por hora.

El Learner Lab no garantiza AWS Budgets ni alarmas de facturación; el aviso es manual y la revisión semanal es el control.

## Recursos

Todo recurso se crea con las etiquetas `proyecto=barriodigital` y `entorno=lab`, para encontrar lo que sigue costando.

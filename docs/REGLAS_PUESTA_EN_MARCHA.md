# Reglas de puesta en marcha (R0–R12)

Copia. Fuente: guillem-os/04_KNOWLEDGE/REGLAS_PUESTA_EN_MARCHA.md (Guillem, 30-nov-2026). Si difieren, manda la fuente.

- **R0.** Reunvo SOLO envía correos en nombre de sus clientes. No lee ni vigila sus respuestas, salvo las del M&A. Ningún texto de la web, el panel o la bienvenida promete leer o mostrar respuestas a otros clientes.
- **R1.** «Funciona» quiere decir resultado comprobado, no estado verde. Tras cada prueba se mira el dato final: la fila escrita, el correo en Enviados, la cifra esperada contra la obtenida. 0 resultados cuenta como fallo hasta demostrar que 0 es correcto.
- **R2.** Cada pieza nueva se prueba por separado antes de meterla en el flujo real: una llamada al proveedor o modelo, una escritura en la tabla, una plantilla renderizada.
- **R3.** Se prueba con el volumen de producción: mismo número de elementos, con sus cuotas (Gmail, Graph, PDFShift, API) y tiempos.
- **R4.** Antes de escribir en una tabla se leen su esquema y sus restricciones (CHECK, UNIQUE, NOT NULL, FK).
- **R5.** Ningún cambio está hecho hasta verlo en una ejecución real. Si el arreglo llega tarde para la tanda del día, se hace una prueba controlada el mismo día o se avisa de que hoy sale mal.
- **R6.** Todo flujo programado tiene alerta de fallo, o entra en el chequeo diario del orquestador.
- **R7.** Se vigila el silencio: si un flujo debería producir algo y lleva más de 2 días hábiles en 0, se investiga.
- **R8.** Los saldos y claves de proveedores se revisan cada semana. Las claves van en credenciales, nunca incrustadas.
- **R9.** Contrato contra configuración: por cliente, una tabla prometido / configurado / comprobado con días, volumen diario, remitente, textos, firma, agenda y panel. Se revisa antes de activar y cada vez que algo cambia.
- **R10.** Antes de cada estreno, alguien que no lo construyó recorre el producto como el cliente: alta, panel, aprobación, correo a prospectos, bienvenida. Lo que confunda o no se cumpla se arregla antes.
- **R11.** Los cambios en flujos de envío se hacen fuera del horario de envío (L-V 09:00-10:00 Madrid) y se prueban antes de la siguiente tanda.
- **R12.** Nada de consultas pesadas en producción. Toda consulta exploratoria lleva LIMIT y `set local statement_timeout = '5s'` dentro de una transacción. Nunca se llama a funciones por fila (p. ej. `reunvo_elegible`) sobre la tabla entera de empresas. Origen: 1-dic-2026, la BD dejó de responder tras una consulta así.

## Checklist antes de activar

Se firma «CHECK OK <qué> <fecha>».

1. Pieza nueva probada sola.
2. Prueba completa con volumen real y dato final revisado.
3. Esquema y restricciones revisados.
4. Alerta o chequeo diario.
5. Contrato contra configuración del cliente.
6. Recorrido como cliente.
7. Primera ejecución programada revisada.

Las tablas R9 de cada cliente no van en este repositorio, que es público: contienen datos de clientes.

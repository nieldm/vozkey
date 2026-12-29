#if DEBUG
// swiftlint:disable line_length
/// The texts of `scripts/kitten/corpus-es.tsv` (the cases of `KittenSpanishReference.json`), for `KittenBench`.
nonisolated enum KittenBenchCorpus {
    static let cases: [(id: String, text: String)] = [
        ("hora-1405", "Son las 14:05"),
        ("hora-0105", "Es la 1:05"),
        ("hora-0000", "Son las 0:00"),
        ("hora-2359", "Son las 23:59"),
        ("hora-0930", "Son las 9:30"),
        ("aviso-asi-sueno", "Así sueno."),
        ("aviso-nada-repetir", "No hay nada que repetir"),
        ("aviso-mateo-termino", "Mateo terminó"),
        ("aviso-alvaro-espera", "Álvaro espera tu respuesta"),
        ("aviso-oscar-nada", "Óscar no ha dicho nada"),
        ("aviso-ines-error", "Inés dio un error"),
        ("aviso-ningun-agente", "No hay ningún Agente"),
        ("aviso-ruben-cerro", "Rubén se cerró, la llamada terminó"),
        ("aviso-toda-respuesta", "Esa era toda la respuesta"),
        ("aviso-varias", "Hay varias terminales «Víctor»: Víctor, Víctor dos"),
        ("aviso-que-digo", "¿Qué le digo a «Raúl»?"),
        ("aviso-carpeta", "No conozco la carpeta proyectos"),
        ("aviso-en-maquina", "En Mac Studio: Lucía, trabajando; Andrés, esperando respuesta; Martín, con error."),
        ("agente-nombres", "Lucía, Mateo, Sofía, Hugo, Elena, Bruno, Carmen, Diego, Julia, Martín, Valeria, Tomás, Irene, Nora, Álvaro, Marta, Gonzalo, Inés, Rubén, Clara."),
        ("agente-nombres-2", "Sergio, Alba, Óscar, Paula, Andrés, Laura, Víctor, Sara, Jorge, Rosa, Ignacio, Eva, Raúl, Olga, Fernando, Nuria, Emilio, Celia, Ramón, Felipe."),
        ("agente-saludo", "Hola, soy Sofía y estoy lista."),
        ("agente-commit", "Hice el commit y el push a main; los tests pasan."),
        ("agente-pull-request", "Abrí un pull request con el arreglo del build."),
        ("agente-claude", "Claude terminó la revisión del código y encontró dos fallos."),
        ("agente-build-falla", "El build falla porque falta una dependencia en el Package.swift."),
        ("ayudante-dictado", "Listo, lo escribí en la nota."),
        ("ayudante-no-entendi", "No entendí bien; ¿me lo repites, por favor?"),
        ("ayudante-enviado", "Enviado a Elena."),
        ("numeros-cardinales", "1, 21, 100, 1000, 2026."),
        ("numeros-decimales", "El modelo pesa 24,5 megas y tarda 0.8 segundos."),
        ("numeros-porcentaje", "La batería está al 87% y bajó un 3,5 % en una hora."),
        ("numeros-anio", "En 1999 no existía; en 2026 ya habla español."),
        ("pregunta-hora", "¿Qué hora es?"),
        ("exclamacion", "¡Qué bien, ya funciona!"),
        ("ortografia-n-ll-y", "El niño se cayó en la calle y lloró mañana y tarde."),
        ("ortografia-rr-r", "El perro de Ramón corre por la carretera; pero el loro no."),
        ("ortografia-czs", "Cecilia cazó cinco zorros en el zoológico de Zaragoza."),
        ("ortografia-gj", "El general gitano jugó con la guitarra junto al jardín."),
        ("ortografia-qu-gu", "Quique quiere que el pingüino siga a la cigüeña por la guerra."),
        ("ortografia-h-x", "Hoy hace calor en México; el examen de xilófono fue exacto."),
        ("ortografia-diptongo", "El río y la ciudad: ahí, baúl, aire, causa, huevo, maíz, oído."),
        ("ortografia-parentesis", "La app (la de VozKey) dicta por voz."),
        ("largo-resumen", "Terminé la tarea que me pediste. Primero revisé el código del teclado y encontré que la conexión por Bluetooth se cortaba cuando el teléfono entraba en reposo. Después cambié la forma en que la app guarda el estado del enlace, para que al volver recupere la sesión sin pedirte nada. También añadí pruebas que comprueban la reconexión, y todas pasan en el simulador. Por último, actualicé la documentación del protocolo con los mensajes nuevos. ¿Quieres que lo pruebe ahora en tu iPhone, o prefieres revisarlo antes?"),
    ]

    static func text(_ id: String) -> String { cases.first { $0.id == id }!.text }
}
// swiftlint:enable line_length
#endif

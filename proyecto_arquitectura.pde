// =====================================================
// DASHBOARD IoT – SISTEMA DE MONITOREO AMBIENTAL
// Compatible con la versión definitiva del firmware Arduino
// Autor: Grok (xAI)
// Descripción: Panel de control desarrollado en Processing que recibe datos
// de un sistema IoT mediante comunicación serial. Muestra temperatura y
// humedad, envía datos a Adafruit IO, y solicita recomendaciones a ChatGPT
// cuando se detectan valores críticos.
// =====================================================

import processing.serial.*;       // Permite la comunicación serial con Arduino
import g4p_controls.*;            // Librería para crear controles gráficos (botones, etiquetas, etc.)
import java.awt.Font;             // Manejo de fuentes tipográficas
import java.net.URL;              // Permite manejar direcciones URL
import java.net.HttpURLConnection;// Permite establecer conexiones HTTP
import java.io.OutputStream;      // Para enviar datos por red
import java.io.InputStream;       // Para recibir datos
import java.io.BufferedReader;    // Para leer texto recibido
import java.io.InputStreamReader; // Convierte flujo de bytes a texto legible


// =====================================================
// VARIABLES PRINCIPALES
// =====================================================

Serial puerto;        // Objeto para manejar la conexión serial con Arduino
float temp = 0, hum = 0;    // Variables para temperatura y humedad
boolean relayOn = false, servoOn = false;  // Estados de actuadores
int alarmState = 0;          // Estado de alarma (0 = apagada, 1 = activa)
boolean emergency = false;   // Estado de emergencia general

// =====================================================
// CONFIGURACIÓN DE CONEXIÓN CON ADAFRUIT IO
// =====================================================

String AIO_USER = "Lu0512";    // Usuario de Adafruit IO
String AIO_KEY  = "aio_yJFK52V5eF8PF95EDeda7jP5cOmr";  // Clave de acceso
int envioIntervalo = 10000;     // Intervalo de envío en milisegundos (10 segundos)
int ultimoEnvio = 0;            // Marca de tiempo del último envío


// =====================================================
// CONFIGURACIÓN DE CONEXIÓN CON LA API DE OPENAI
// =====================================================

String OPENAI_API_KEY = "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";  // Clave de API para acceder al modelo ChatGPT
boolean chatgptActivo = true;           // Controla si se puede enviar una nueva solicitud
float umbralTemp = 28;                  // Temperatura a partir de la cual se pide recomendación


// =====================================================
// FUENTES PARA EL DISEÑO VISUAL
// =====================================================

PFont fTitulo, fLabel, fDato, fMini;  // Tipos de letra para diferentes secciones


// =====================================================
// CONTROLES DE INTERFAZ
// =====================================================

GButton btnParo;   // Botón para paro de emergencia
GLabel lblEstado;  // Etiqueta de estado general
GLabel lblTitulo;  // Etiqueta del título (no usada directamente)


// =====================================================
// FUNCIÓN SETUP() – CONFIGURACIÓN INICIAL
// =====================================================

void setup() {
  size(800, 560);          // Tamaño de la ventana
  smooth(8);               // Suaviza los bordes
  configurarFuentes();     // Carga las fuentes personalizadas
  crearInterfaz();         // Crea los botones y etiquetas

  printArray(Serial.list());  // Muestra los puertos disponibles
  String nombrePuerto = Serial.list()[0];  // Selecciona el primer puerto disponible
  puerto = new Serial(this, nombrePuerto, 9600);  // Inicia la conexión a 9600 baudios
  puerto.bufferUntil('\n');  // Lee hasta encontrar un salto de línea
}


// =====================================================
// CONFIGURACIÓN DE FUENTES
// =====================================================

void configurarFuentes() {
  fTitulo = createFont("Segoe UI Bold", 36);
  fLabel  = createFont("Segoe UI Semibold", 18);
  fDato   = createFont("Consolas Bold", 58);
  fMini   = createFont("Segoe UI", 14);
}


// =====================================================
// FUNCIÓN DRAW() – BUCLE PRINCIPAL DE DIBUJO
// =====================================================

void draw() {
  background(25, 30, 45);     // Fondo oscuro
  dibujarEncabezado();        // Dibuja el título
  dibujarPanel();             // Dibuja las lecturas de temperatura y humedad
  dibujarEstadoSistema();     // Muestra el estado general

  // Envía datos a Adafruit IO cada cierto intervalo
  if (millis() - ultimoEnvio > envioIntervalo) {
    enviarAdafruit("temperatura", temp);
    enviarAdafruit("humedad", hum);
    ultimoEnvio = millis(); // Actualiza el contador
  }
}


// =====================================================
// SECCIÓN DE INTERFAZ GRÁFICA
// =====================================================

void dibujarEncabezado() {
  fill(255);
  textFont(fTitulo);
  textAlign(CENTER, TOP);
  text("SISTEMA DE MONITOREO AMBIENTAL IoT", width/2, 25);

  fill(100, 200, 255);
  textFont(fMini);
  text("Revisión remota en tiempo real", width/2, 70);
}


// Dibuja el panel de temperatura y humedad
void dibujarPanel() {
  int x = 80, y = 110, w = 640, h = 200;

  // Dibuja una sombra alrededor del panel
  fill(0, 0, 0, 100);
  noStroke();
  rect(x-6, y-6, w+12, h+12, 20);

  // Fondo del panel
  fill(35, 40, 65);
  stroke(90, 160, 255);
  strokeWeight(2.5);
  rect(x, y, w, h, 18);

  // Dibuja los valores
  fill(255, 130, 130);
  textFont(fDato);
  textAlign(LEFT, TOP);
  text(nf(temp, 0, 1) + " °C", x+40, y+40);

  fill(120, 200, 255);
  textAlign(RIGHT, TOP);
  text(int(hum) + " %", x+w-40, y+40);

  // Etiquetas informativas
  fill(210, 230, 255);
  textFont(fLabel);
  textAlign(LEFT, TOP);
  text("Temperatura", x+40, y+120);
  textAlign(RIGHT, TOP);
  text("Humedad", x+w-40, y+120);
}


// Muestra el estado del sistema (normal, alarma o emergencia)
void dibujarEstadoSistema() {
  int yBase = 340;

  String estadoTexto = emergency ? "PARO DE EMERGENCIA" :
                        alarmState == 1 ? "ALARMA ACTIVA" :
                        "SISTEMA NORMAL";

  // Cambia el color según el estado
  fill(emergency ? color(255,80,80) :
        alarmState == 1 ? color(255,180,80) :
        color(90,255,130));
  textFont(createFont("Arial Black", 32));
  textAlign(CENTER, TOP);
  text(estadoTexto, width/2, yBase);

  // Muestra estados individuales
  fill(200);
  textFont(fLabel);
  text("Relevador: " + (relayOn ? "ON" : "OFF") +
       "   |   Servo: " + (servoOn ? "ON" : "OFF") +
       "   |   Alarma: " + (alarmState == 1 ? "ON" : "OFF"),
       width/2, yBase + 60);
}


// =====================================================
// CONTROLES INTERACTIVOS
// =====================================================

void crearInterfaz() {
  // Etiqueta de estado
  lblEstado = new GLabel(this, 80, 440, 400, 40);
  lblEstado.setText("Monitoreando...");
  lblEstado.setFont(new Font("Segoe UI", Font.BOLD, 18));
  lblEstado.setLocalColorScheme(GCScheme.GREEN_SCHEME);

  // Botón de paro de emergencia
  btnParo = new GButton(this, 520, 430, 180, 80, "PARO DE EMERGENCIA");
  btnParo.setFont(new Font("Arial Black", Font.BOLD, 16));
  btnParo.setLocalColorScheme(GCScheme.RED_SCHEME);
}


// Evento al presionar el botón de paro
public void handleButtonEvents(GButton button, GEvent event) {
  if (button == btnParo && event == GEvent.CLICKED) {
    puerto.write("OFF\n");                 // Envía la orden de paro al Arduino
    lblEstado.setText("Enviando orden de PARO...");
    delay(500);
    lblEstado.setText("Monitoreando...");
  }
}


// =====================================================
// COMUNICACIÓN SERIAL CON ARDUINO
// =====================================================

void serialEvent(Serial p) {
  String linea = p.readStringUntil('\n');
  if (linea == null) return;
  linea = trim(linea);
  String[] v = split(linea, ',');

  // Arduino envía los datos en el formato:
  // temp,hum,alarm,relayOn,servoOn,emergency
  if (v.length == 6) {
    temp = float(v[0]);
    hum = float(v[1]);
    alarmState = int(v[2]);
    relayOn = v[3].equals("1");
    servoOn = v[4].equals("1");
    emergency = v[5].equals("1");
  }

  // Si la temperatura supera el umbral, se consulta ChatGPT
  if (temp > umbralTemp && chatgptActivo) {
    println("Temperatura crítica detectada: " + temp + " °C");
    String prompt = "Tengo un sistema IoT que detecta una temperatura de " + temp +
                    "°C y humedad de " + hum + "%. Recomienda tres acciones que debería tomar.";
    String respuesta = consultarChatGPT(prompt);
    println("Recomendación de ChatGPT:\n" + respuesta);
    lblEstado.setText("Recomendación recibida");

    // Muestra una alerta emergente con la respuesta
    javax.swing.SwingUtilities.invokeLater(new Runnable() {
      public void run() {
        javax.swing.JOptionPane.showMessageDialog(
          null,
          "Recomendación de ChatGPT:\n\n" + respuesta,
          "Asistente IoT - Acción sugerida",
          javax.swing.JOptionPane.INFORMATION_MESSAGE
        );
      }
    });

    chatgptActivo = false;  // Evita enviar múltiples solicitudes seguidas
  }
}


// =====================================================
// ENVÍO DE DATOS A ADAFRUIT IO
// =====================================================

void enviarAdafruit(String feed, float valor) {
  try {
    // Construye la URL del feed
    String url = "https://io.adafruit.com/api/v2/" + AIO_USER + "/feeds/" + feed + "/data";
    String data = "{\"value\":\"" + valor + "\"}";

    // Establece conexión HTTP
    URL u = new URL(url);
    HttpURLConnection conn = (HttpURLConnection)u.openConnection();
    conn.setRequestMethod("POST");
    conn.setDoOutput(true);
    conn.setRequestProperty("Content-Type", "application/json");
    conn.setRequestProperty("X-AIO-Key", AIO_KEY);

    // Envía el dato
    OutputStream os = conn.getOutputStream();
    os.write(data.getBytes());
    os.flush();
    os.close();
    conn.getInputStream().close();
    conn.disconnect();

    println("Enviado a Adafruit IO → " + feed + ": " + valor);
  } catch (Exception e) {
    println("Error al enviar a Adafruit IO: " + e);
  }
}


// =====================================================
// CONSULTA A LA API DE CHATGPT
// =====================================================

String consultarChatGPT(String prompt) {
  try {
    // Construye la solicitud JSON
    String url = "https://api.openai.com/v1/chat/completions";
    String json = "{\"model\": \"gpt-3.5-turbo\", " +
                  "\"messages\": [{" +
                  "\"role\": \"system\", \"content\": \"Eres un asistente IoT experto que da recomendaciones breves y claras.\"," +
                  "\"role\": \"user\", \"content\": \"" + prompt.replace("\"", "\\\"") + "\"}]}";

    // Crea la conexión HTTP
    URL u = new URL(url);
    HttpURLConnection conn = (HttpURLConnection) u.openConnection();
    conn.setRequestMethod("POST");
    conn.setDoOutput(true);
    conn.setRequestProperty("Content-Type", "application/json");
    conn.setRequestProperty("Authorization", "Bearer " + OPENAI_API_KEY);

    // Envía el JSON
    OutputStream os = conn.getOutputStream();
    os.write(json.getBytes("UTF-8"));
    os.flush();
    os.close();

    // Lee la respuesta de la API
    BufferedReader br = new BufferedReader(new InputStreamReader(conn.getInputStream(), "UTF-8"));
    StringBuilder sb = new StringBuilder();
    String line;
    while ((line = br.readLine()) != null) sb.append(line);
    br.close();
    conn.disconnect();

    String respuestaCompleta = sb.toString();
    println("Respuesta JSON:\n" + respuestaCompleta);

    // Busca el campo "content" dentro del JSON
    String clave = "\"content\":";
    int start = respuestaCompleta.indexOf(clave);
    if (start != -1) {
      start = respuestaCompleta.indexOf("\"", start + clave.length());
      int end = respuestaCompleta.indexOf("\"", start + 1);
      if (start != -1 && end != -1) {
        String texto = respuestaCompleta.substring(start + 1, end);
        texto = texto.replace("\\n", "\n").replace("\\\"", "\"");
        return texto;
      }
    }

    // Si no se encuentra contenido válido
    return "No se pudo interpretar la respuesta de ChatGPT.";

  } catch (Exception e) {
    println("Error consultando ChatGPT: " + e);
    return "Error en la conexión con ChatGPT.";
  }
}

#include <DHT.h>
#include <EEPROM.h>
#include <Wire.h>
#include <LiquidCrystal_I2C.h>
#include <Servo.h>

// ==========================================================
// CLASE BASE: SistemaBase
// Encargada de inicializar sensores, LCD, EEPROM y lectura básica.
// ==========================================================
class SistemaBase {
protected:
  // Pines principales de sensores y actuadores
  const uint8_t DHT_PIN = 2;
  const uint8_t POT_PIN = A0;
  const uint8_t RELAY_PIN = 4;

  // Componentes principales
  LiquidCrystal_I2C lcd;
  DHT dht;

  // Variables de sensores
  float temp = 0, hum = 0;
  unsigned long lastRead = 0;   // tiempo del último muestreo
  float tempBuffer[10];         // para promediar temperatura
  int bufferIndex = 0;
  int buzzInterval = 200;       // intervalo del buzzer

  #define EEPROM_ADDR 0          // dirección base de almacenamiento

public:
  // Constructor: inicializa los objetos con sus pines correspondientes
  SistemaBase() : lcd(0x27, 16, 2), dht(DHT_PIN, DHT11) {}

  // Configura el sistema al iniciar
  void begin() {
    Serial.begin(9600);
    dht.begin();
    lcd.init(); 
    lcd.backlight();

    pinMode(POT_PIN, INPUT);
    pinMode(RELAY_PIN, OUTPUT);
    digitalWrite(RELAY_PIN, HIGH);  // el relé se mantiene inactivo (HIGH)

    mostrarInicio();
  }

  // Muestra en la LCD el valor promedio anterior guardado en EEPROM
  void mostrarInicio() {
    float avg = readEEPROM();
    lcd.clear();
    lcd.setCursor(0, 0);
    lcd.print("Avg Prev: ");
    lcd.print(avg, 1);
    lcd.setCursor(0, 1);
    lcd.print("Iniciando...");
    delay(2000);
    lcd.clear();
  }

  // Actualiza lectura de sensores cada 5 segundos
  void updateSensors() {
    if (millis() - lastRead >= 5000) {
      hum = dht.readHumidity();
      temp = dht.readTemperature();
      if (isnan(temp) || isnan(hum)) return; // validación de lectura

      tempBuffer[bufferIndex] = temp;
      bufferIndex = (bufferIndex + 1) % 10; // rotación del buffer
      saveEEPROM();
      lastRead = millis();
    }
  }

  // Ajusta el intervalo del buzzer según el potenciómetro
  void updatePot() {
    int val = analogRead(POT_PIN);
    buzzInterval = map(val, 0, 1023, 100, 1000);
  }

  // Actualiza la información mostrada en la LCD
  void updateLCD(const char* extra) {
    lcd.clear();
    lcd.setCursor(0, 0);
    lcd.print("T:");
    lcd.print(temp, 1);
    lcd.print("C H:");
    lcd.print(hum, 0);
    lcd.print("%");
    lcd.setCursor(0, 1);
    lcd.print(extra);
  }

  // Envía los datos a través del puerto serial
  void sendSerial(bool relayOn, bool servoOn, int alarm, bool emergency) {
    Serial.print(temp, 1); Serial.print(",");
    Serial.print(hum, 0); Serial.print(",");
    Serial.print(alarm); Serial.print(",");
    Serial.print(relayOn ? "1" : "0"); Serial.print(",");
    Serial.print(servoOn ? "1" : "0"); Serial.print(",");
    Serial.println(emergency ? "1" : "0");
  }

private:
  // Guarda el promedio de temperatura en EEPROM
  void saveEEPROM() {
    float sum = 0;
    for (int i = 0; i < 10; i++) sum += tempBuffer[i];
    float avg = sum / 10;
    byte* p = (byte*)&avg;
    for (int i = 0; i < 4; i++) EEPROM.update(EEPROM_ADDR + i, *p++);
  }

  // Lee el último promedio guardado en EEPROM
  float readEEPROM() {
    float val = 0;
    byte* p = (byte*)&val;
    for (int i = 0; i < 4; i++) *p++ = EEPROM.read(EEPROM_ADDR + i);
    return val;
  }

  // Permite que la clase hija acceda a variables privadas
  friend class AlarmaTemperatura;
};

// ==========================================================
// CLASE DERIVADA: AlarmaTemperatura
// Controla el sistema completo: alarmas, paro, servo, buzzer y LED.
// ==========================================================
class AlarmaTemperatura : public SistemaBase {
private:
  // Pines de control adicionales
  const uint8_t BUTTON_PIN = 3;
  const uint8_t BUZZER_PIN = 8;
  const uint8_t LED_R = 9;
  const uint8_t LED_G = 10;
  const uint8_t SERVO_PIN = 5;

  // Actuador servo
  Servo servo;

  // Variables de control del sistema
  int alarmState = 0;
  bool emergencyStop = false;
  unsigned long lastBuzz = 0;
  bool servoActive = false;
  unsigned long lastServoUpdate = 0;
  int servoAngle = 0;
  int servoDirection = 1;

  // Control de intervalos de actualización
  unsigned long lastPotUpdate = 0;
  unsigned long lastDisplayUpdate = 0;
  unsigned long lastEmergencyBlink = 0;

  const unsigned long POT_INTERVAL = 150;
  const unsigned long DISPLAY_INTERVAL = 2000;

public:
  // Inicializa los componentes del sistema
  void begin() {
    SistemaBase::begin();

    pinMode(BUTTON_PIN, INPUT_PULLUP);
    pinMode(LED_R, OUTPUT);
    pinMode(LED_G, OUTPUT);
    pinMode(BUZZER_PIN, OUTPUT);
    digitalWrite(LED_G, HIGH);
    digitalWrite(BUZZER_PIN, LOW);

    servo.attach(SERVO_PIN);
    servo.write(0);
  }

  // Bucle principal del sistema
  void run() {
    unsigned long now = millis();

    // 1. Revisión del botón de paro
    if (digitalRead(BUTTON_PIN) == LOW && !emergencyStop) {
      emergencyStop = true;
      pararTodoAhora();
      delay(300);
      return;
    }

    // 2. Reactivación automática cuando la temperatura baja
    if (emergencyStop && temp < 28.0 && digitalRead(BUTTON_PIN) == HIGH) {
      emergencyStop = false;
      alarmState = 0;
      servoActive = false;
      servo.write(0);
      digitalWrite(LED_R, LOW);
      digitalWrite(LED_G, HIGH);
      digitalWrite(RELAY_PIN, HIGH);
      digitalWrite(BUZZER_PIN, LOW);
      
      Serial.println("SISTEMA REACTIVADO - VOLVIENDO AL INICIO");
      mostrarInicio(); // vuelve al mismo estado que al encender
    }

    // 3. Modo de paro total (emergencia activa)
    if (emergencyStop) {
      updateSensors();  // el sensor DHT11 sigue funcionando

      // Parpadeo en pantalla LCD mientras está en paro
      if (now - lastEmergencyBlink > 600) {
        lcd.clear();
        lcd.setCursor(0, 0);
        lcd.print("!! PARO TOTAL !!");
        lcd.setCursor(0, 1);
        lcd.print("T<28 para reset");
        lastEmergencyBlink = now;
      }

      // Envía estado al sistema de monitoreo (Processing)
      if (now - lastDisplayUpdate >= 2000) {
        sendSerial(false, false, 0, true);
        lastDisplayUpdate = now;
      }

      delay(50);
      return;
    }

    // 4. Funcionamiento normal
    if (now - lastPotUpdate >= POT_INTERVAL) {
      updatePot();
      lastPotUpdate = now;
    }

    updateSensors();              // Lectura de temperatura y humedad
    processAlarm(now);            // Control de alarma según temperatura
    controlBuzzer(now);           // Activación del buzzer
    controlServo(now);            // Movimiento del servo motor

    // Actualización periódica de pantalla y datos
    if (now - lastDisplayUpdate >= DISPLAY_INTERVAL) {
      updateLCD(getLCDText());
      sendSerial(digitalRead(RELAY_PIN) == LOW, servoActive, alarmState, false);
      lastDisplayUpdate = now;
    }

    checkCommands(); // revisión de comandos seriales
    delay(50);
  }

private:
  // Apaga todo inmediatamente
  void pararTodoAhora() {
    alarmState = 0;
    digitalWrite(LED_R, LOW);
    digitalWrite(LED_G, LOW);
    digitalWrite(BUZZER_PIN, LOW);
    digitalWrite(RELAY_PIN, HIGH);
    servoActive = false;
    servo.write(0);

    Serial.println("!!! PARO DE EMERGENCIA ACTIVADO !!!");

    // Parpadeo del LED verde como confirmación del paro
    for (int i = 0; i < 6; i++) {
      digitalWrite(LED_G, HIGH); delay(200);
      digitalWrite(LED_G, LOW);  delay(200);
    }
  }

  // Activa o desactiva la alarma según la temperatura
  void processAlarm(unsigned long now) {
    if (temp > 28.0 && alarmState == 0) {
      alarmState = 1;
      digitalWrite(LED_R, HIGH);
      digitalWrite(LED_G, LOW);
      digitalWrite(RELAY_PIN, LOW);
      servoActive = true;
    }
    else if (temp <= 27.0 && alarmState == 1) {
      alarmState = 0;
      digitalWrite(LED_R, LOW);
      digitalWrite(LED_G, HIGH);
      digitalWrite(RELAY_PIN, HIGH);
      servoActive = false;
      servo.write(0);
      digitalWrite(BUZZER_PIN, LOW);
    }
  }

  // Control del buzzer intermitente
  void controlBuzzer(unsigned long now) {
    if (alarmState && now - lastBuzz >= buzzInterval) {
      digitalWrite(BUZZER_PIN, !digitalRead(BUZZER_PIN));
      lastBuzz = now;
    }
    else if (!alarmState) digitalWrite(BUZZER_PIN, LOW);
  }

  // Control del movimiento del servo
  void controlServo(unsigned long now) {
    if (servoActive && now - lastServoUpdate >= 50) {
      servoAngle += servoDirection * 8;
      if (servoAngle >= 150) servoDirection = -1;
      if (servoAngle <= 30) servoDirection = 1;
      servo.write(servoAngle);
      lastServoUpdate = now;
    }
  }

  // Texto de estado mostrado en la LCD
  const char* getLCDText() {
    static char text[17];
    snprintf(text, 17, "R:%s S:%s A:%s",
             digitalRead(RELAY_PIN) == LOW ? "ON " : "OFF",
             servoActive ? "ON " : "OFF",
             alarmState ? "ON " : "OFF");
    return text;
  }

  // Revisión de comandos recibidos por el puerto serial (desde Processing)
  void checkCommands() {
    if (Serial.available()) {
      String cmd = Serial.readStringUntil('\n');
      cmd.trim();
      if (cmd == "OFF") {
        emergencyStop = true;
        pararTodoAhora();
      }
    }
  }
};

// ==========================================================
// OBJETO GLOBAL DEL SISTEMA
// ==========================================================
AlarmaTemperatura sistema;

// Configuración inicial
void setup() {
  sistema.begin();
}

// Bucle principal
void loop() {
  sistema.run();
}
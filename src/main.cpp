#include <Arduino.h>
#include <ESP32Servo.h>

constexpr uint8_t servoPin = 33;
constexpr int neutralAngle = 90;
constexpr int ejectAngle = 38;
constexpr int ejectButtonPin = 15;
constexpr int cartridgeSensorPin = 5;
constexpr int redLedPin = 2;
constexpr unsigned long servoMovementTime = 1500;
constexpr unsigned long buttonDebounceTime = 50;
constexpr unsigned long redLedOnTime = 4000;
Servo servo;
bool cartridgeInserted = false;
int statEjectButtonPrev;
int statCartridgeSensor;
int statCartridgeSensorPrev;
int statEjectButton;
int statEjectButtonRawPrev;
int servoPosition = 0; // 0: neutral, 1: eject
bool servoMoving = false;
unsigned long servoMovementStartedAt = 0;
unsigned long buttonStateChangedAt = 0;
bool redLedActive = false;
unsigned long redLedTurnedOnAt = 0;

void startServoMove(int targetAngle, int targetPosition) {
  if (servoMoving || servoPosition == targetPosition) {
    return;
  }

  servo.attach(servoPin);
  servo.write(targetAngle);
  servoMovementStartedAt = millis();
  servoMoving = true;
  servoPosition = targetPosition;
}

void updateServo() {
  if (servoMoving && millis() - servoMovementStartedAt >= servoMovementTime) {
    if (servoPosition == 1) {
      servo.detach();
    }
    servoMoving = false;
  }
}

void setRedLedError() {
  digitalWrite(redLedPin, HIGH);
  redLedActive = true;
  redLedTurnedOnAt = millis();
}

void clearRedLed() {
  digitalWrite(redLedPin, LOW);
  redLedActive = false;
}

void updateRedLed() {
  if (redLedActive && millis() - redLedTurnedOnAt >= redLedOnTime) {
    clearRedLed();
  }
}

void moveCartridge(){
  if(servoPosition == 0) {
    startServoMove(ejectAngle, 1);
    Serial.println("Moviendo a la posición de expulsión");
  } else if (servoPosition == 1) {
    startServoMove(neutralAngle, 0);
    Serial.println("Volviendo a la posición neutral");
  }
}

void setup() {
  Serial.begin(9600);
  pinMode(ejectButtonPin, INPUT_PULLUP);
  pinMode(cartridgeSensorPin, INPUT_PULLUP);
  pinMode(redLedPin, OUTPUT);
  clearRedLed();
  statCartridgeSensor = digitalRead(cartridgeSensorPin);
  statCartridgeSensorPrev = statCartridgeSensor;
  statEjectButton = digitalRead(ejectButtonPin);
  statEjectButtonPrev = statEjectButton;
  statEjectButtonRawPrev = statEjectButton;
  servo.attach(servoPin);
  servo.write(neutralAngle);
  delay(servoMovementTime);
  servoPosition = 0;
  servoMoving = false;
}

bool waitForSerialCommand(String &command, unsigned long timeoutMs) {
  unsigned long waitStartedAt = millis();
  String buffer = "";

  while (millis() - waitStartedAt < timeoutMs) {
    while (Serial.available() > 0) {
      char incoming = static_cast<char>(Serial.read());

      if (incoming == '\n' || incoming == '\r') {
        buffer.trim();
        if (buffer.length() > 0) {
          command = buffer;
          return true;
        }
      } else {
        buffer += incoming;
      }
    }

    delay(10);
  }

  return false;
}

bool readSerialLineNonBlocking(String &command) {
  static String buffer = "";

  while (Serial.available() > 0) {
    char incoming = static_cast<char>(Serial.read());

    if (incoming == '\n' || incoming == '\r') {
      buffer.trim();
      if (buffer.length() > 0) {
        command = buffer;
        buffer = "";
        return true;
      }
    } else {
      buffer += incoming;
    }
  }

  return false;
}

void handleBackgroundHostHandshake() {
  String command = "";

  if (!readSerialLineNonBlocking(command)) {
    return;
  }

  if (command == "HELLO") {
    Serial.println("ALIVE");
  }
}

bool checkSteamOSEjectStatus(){
  constexpr unsigned long hostAliveTimeout = 1000;
  constexpr unsigned long steamOSResponseTimeout = 5000;
  String command = "";

  // If the host is not connected, allow ejection.
  if (!Serial) {
    clearRedLed();
    return true;
  }

  Serial.println("HELLO");

  // If host doesn't answer ALIVE quickly, assume host is off and allow ejection.
  if (!waitForSerialCommand(command, hostAliveTimeout)) {
    clearRedLed();
    Serial.println("Host sin respuesta (ALIVE). Se asume apagado.");
    return true;
  }

  if (command == "HOST_OFF") {
    clearRedLed();
    Serial.println("Host apagado. Se permite la expulsión.");
    return true;
  }

  if (command != "ALIVE") {
    setRedLedError();
    Serial.println("Respuesta inesperada al HELLO.");
    return false;
  }

  Serial.println("EJECT_STATUS");

  // Wait up to 5 seconds for SteamOS to answer.
  while (waitForSerialCommand(command, steamOSResponseTimeout)) {
    if (command == "SAFE_TO_EJECT") {
      clearRedLed();
      Serial.println("El juego puede ser expulsado de manera segura.");
      return true;
    }

    if (command == "ERROR") {
      setRedLedError();
      Serial.println("Error: El juego aún está en uso y no se puede expulsar.");
      return false;
    }

    if (command == "HOST_OFF") {
      clearRedLed();
      Serial.println("Host apagado. Se permite la expulsión.");
      return true;
    }

    // Ignore unrelated lines and keep waiting until timeout.
    command = "";
  }

  setRedLedError();
  Serial.println("Timeout: SteamOS no respondió a tiempo.");
  return false;
}

void loop() {
  
  handleBackgroundHostHandshake();
  updateServo();
  updateRedLed();
  statCartridgeSensor = digitalRead(cartridgeSensorPin);
  statEjectButton = digitalRead(ejectButtonPin);

  // 1. Update the inserted cartridge state.
  if (statCartridgeSensor == LOW)
  {
    cartridgeInserted = true;
  }
  else
  {
    cartridgeInserted = false;
  }
  
  // 2. Debounce the button without blocking sensor reads.
  if (statEjectButton != statEjectButtonRawPrev) {
    buttonStateChangedAt = millis();
    statEjectButtonRawPrev = statEjectButton;
  }

  if (millis() - buttonStateChangedAt >= buttonDebounceTime &&
      statEjectButton != statEjectButtonPrev) {
    statEjectButtonPrev = statEjectButton;

    if (statEjectButton == LOW && !servoMoving) {
      
      if (cartridgeInserted == true) {
        if (checkSteamOSEjectStatus()) {
          startServoMove(ejectAngle, 1);
        }
      }
      else
      {
        moveCartridge(); // Switch the servo position if no cartridge is inserted
      }  
    }
    else if (statEjectButton == HIGH) {
      Serial.println("Botón de expulsión liberado");
    }
  }

  if(statCartridgeSensor != statCartridgeSensorPrev) {
    if(statCartridgeSensor == LOW) {
      if (!servoMoving) {
        startServoMove(neutralAngle, 0);
      }
      Serial.println("Cartucho insertado");
    } else {
      Serial.println("Cartucho ejectado");
    }
  }

  // 3. Store the current states for the next loop iteration.
  statCartridgeSensorPrev = statCartridgeSensor;

}


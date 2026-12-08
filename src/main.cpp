#include <Arduino.h>
#include <ESP32Servo.h>

constexpr uint8_t cartridgeServoPin = 33;
constexpr uint8_t coverServoPin = 25;
constexpr int neutralAngle = 90;
constexpr int ejectAngle = 38;
constexpr int coverOpenAngle = 30;
constexpr int coverClosedAngle = 58;
constexpr int ejectButtonPin = 15;
constexpr int cartridgeSensorPin = 5;
constexpr int redLedPin = 2;
constexpr unsigned long servoMovementTime = 1500;
constexpr unsigned long buttonDebounceTime = 50;
constexpr unsigned long redLedOnTime = 3000;
constexpr unsigned long forceEjectHoldTime = 5000;
Servo cartridgeServo;
Servo coverServo;
bool cartridgeInserted = false;
int statEjectButtonPrev;
int statCartridgeSensor;
int statCartridgeSensorPrev;
int statEjectButton;
int statEjectButtonRawPrev;
int cartridgeServoPosition = 0; // 0: neutral, 1: eject
int coverServoPosition = 0; // 0: closed, 1: open
bool cartridgeServoMoving = false;
unsigned long cartridgeServoMovementStartedAt = 0;
bool coverServoMoving = false;
unsigned long coverServoMovementStartedAt = 0;
bool ejectSequenceActive = false;
unsigned long ejectSequenceCartridgeMoveAt = 0;
constexpr unsigned long ejectSequenceDelayAfterCover = 500;
bool cartridgeInsertionSequenceActive = false;
unsigned long cartridgeInsertionCoverCloseAt = 0;
constexpr unsigned long cartridgeInsertionDelayBeforeCover = 2000;
unsigned long buttonStateChangedAt = 0;
bool redLedActive = false;
unsigned long redLedTurnedOnAt = 0;
bool ejectButtonPressed = false;
unsigned long ejectButtonPressStartedAt = 0;
bool forceEjectTriggered = false;

void startCartridgeServoMove(int targetAngle, int targetPosition) {
  if (cartridgeServoMoving || cartridgeServoPosition == targetPosition) {
    return;
  }

  cartridgeServo.attach(cartridgeServoPin);
  cartridgeServo.write(targetAngle);
  cartridgeServoMovementStartedAt = millis();
  cartridgeServoMoving = true;
  cartridgeServoPosition = targetPosition;
}

void startCoverServoMove(int targetAngle, int targetPosition) {
  if (coverServoMoving || coverServoPosition == targetPosition) {
    return;
  }

  coverServo.attach(coverServoPin);
  coverServo.write(targetAngle);
  coverServoMovementStartedAt = millis();
  coverServoMoving = true;
  coverServoPosition = targetPosition;
}

void updateServo() {
  if (cartridgeServoMoving && millis() - cartridgeServoMovementStartedAt >= servoMovementTime) {
    if (cartridgeServoPosition == 1) {
      cartridgeServo.detach();
    }
    cartridgeServoMoving = false;
  }

   if (coverServoMoving && millis() - coverServoMovementStartedAt >= servoMovementTime) {
    if (coverServoPosition == 1) {
      coverServo.detach();
    }
    coverServoMoving = false;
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

void startEjectSequence() {
  if (ejectSequenceActive || cartridgeServoMoving || coverServoMoving) {
    return;
  }

  startCoverServoMove(coverOpenAngle, 1);
  ejectSequenceCartridgeMoveAt = millis() + servoMovementTime + ejectSequenceDelayAfterCover;
  ejectSequenceActive = true;
  Serial.println("Secuencia de expulsión iniciada: tapa abierta");
}

void updateEjectSequence() {
  if (!ejectSequenceActive) {
    return;
  }

  if (millis() < ejectSequenceCartridgeMoveAt) {
    return;
  }

  startCartridgeServoMove(ejectAngle, 1);
  ejectSequenceActive = false;
  Serial.println("Secuencia de expulsión: cartucho en posición de expulsión");
}

void updateCartridgeInsertionSequence() {
  if (!cartridgeInsertionSequenceActive ||
      millis() - cartridgeInsertionCoverCloseAt < cartridgeInsertionDelayBeforeCover) {
    return;
  }

  startCoverServoMove(coverClosedAngle, 0);
  cartridgeInsertionSequenceActive = false;
  Serial.println("Secuencia de inserción: tapa cerrada");
}

void moveCartridge() {
  const int targetPosition = (cartridgeServoPosition == 0) ? 1 : 0;

  if (targetPosition == 1) {
    startCoverServoMove(coverOpenAngle, 1);
    startCartridgeServoMove(ejectAngle, 1);
    Serial.println("Moviendo servos a la posición de expulsión");
  } else {
    startCoverServoMove(coverClosedAngle, 0);
    startCartridgeServoMove(neutralAngle, 0);
    Serial.println("Volviendo servos a la posición neutral");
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

  // Initialize the cartridge servo to the neutral position
  cartridgeServo.attach(cartridgeServoPin);
  cartridgeServo.write(neutralAngle);
  delay(servoMovementTime);

  // Initialize the cover servo to the closed position
  coverServo.attach(coverServoPin);
  coverServo.write(coverClosedAngle);
  delay(servoMovementTime);

  cartridgeServoPosition = 0;
  coverServoPosition = 0;
  cartridgeServoMoving = false;
  coverServoMoving = false;
  ejectSequenceActive = false;
  cartridgeInsertionSequenceActive = false;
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
  updateEjectSequence();
  updateCartridgeInsertionSequence();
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

    if (statEjectButton == LOW) {
      ejectButtonPressed = true;
      ejectButtonPressStartedAt = millis();
      forceEjectTriggered = false;

      if (!cartridgeServoMoving && !coverServoMoving &&
        !ejectSequenceActive && !cartridgeInsertionSequenceActive) {
        if (cartridgeInserted == true) {
          if (checkSteamOSEjectStatus()) {
            startEjectSequence();
          }
        }
        else
        {
          moveCartridge(); // Switch both servos when no cartridge is inserted
        }
      }
    }
    else if (statEjectButton == HIGH) {
      ejectButtonPressed = false;
      forceEjectTriggered = false;
      Serial.println("Botón de expulsión liberado");
    }
  }

  // Safety fallback: force ejection if the button stays held for 5s, even if
  // the host reported an error or the cartridge sensor never detected removal.
  if (ejectButtonPressed && !forceEjectTriggered && cartridgeInserted &&
      !cartridgeServoMoving && !coverServoMoving && !ejectSequenceActive &&
      !cartridgeInsertionSequenceActive &&
      millis() - ejectButtonPressStartedAt >= forceEjectHoldTime) {
    forceEjectTriggered = true;
    clearRedLed();
    Serial.println("Expulsión forzada: botón mantenido 5s, ignorando respuesta del host");
    startEjectSequence();
  }

  if(statCartridgeSensor != statCartridgeSensorPrev) {
    if(statCartridgeSensor == LOW) {
      if (!cartridgeServoMoving && !coverServoMoving && !ejectSequenceActive &&
          !cartridgeInsertionSequenceActive) {
        startCartridgeServoMove(neutralAngle, 0);
        cartridgeInsertionCoverCloseAt = millis();
        cartridgeInsertionSequenceActive = true;
        Serial.println("Cartucho detectado: moviendo cartridgeServo a neutral");
      }
      Serial.println("Cartucho insertado");
    } else {
      Serial.println("Cartucho ejectado");
    }
  }

  // 3. Store the current states for the next loop iteration.
  statCartridgeSensorPrev = statCartridgeSensor;

}


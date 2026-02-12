#ifndef BUTTON_H
#define BUTTON_H

#include <driver/gpio.h>

#define BUTTON_GPIO_PIN 0

extern volatile bool buttonPressed;

void buttonInit();
void handleButtonPress();

#endif

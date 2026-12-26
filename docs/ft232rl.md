# FT232RL wiring

This is one adapter that works, not the only one. It is the board the app was tried with on an MR-03 VE, an MA-030 EVO2 and MR-04 EVO2 cars.

![FT232RL wiring](wiring.png)

You need an FT232RL USB board with a 3.3 V setting, one 1k resistor and a 4-pin plug that fits the car's ICS connector.

1. Set the board to **3.3 V**, not 5 V.
2. Connect **RXD** straight to plug **pin 2** (signal).
3. Connect **TXD** through the **1k resistor** to the same pin 2.
4. Connect **GND** to plug **pin 4** (ground).
5. Leave VCC, DTR and CTS empty. The car runs on its own batteries.

## Find pin 4 before you connect
1. Switch the car off and take the batteries out.
2. Set a multimeter to continuity (beep). Hold one probe on the battery's negative contact.
3. Touch the other probe to each **end** pin of the car's ICS connector. The one that beeps is pin 4. Counting from it as one, the third pin is pin 2.

If neither end pin beeps, or both do, do not connect it.

## Check it without a car
Join RXD to the far end of the resistor, plug in the board and press **Read car**. The app should say the adapter works but the car did not answer. That means the wiring sends and receives.

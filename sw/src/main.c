/* Application entry point supplied by the synth controller implementation. */
int synth_controller_main(void);

int main(void)
{
    /* The board runtime calls this conventional entry point, which delegates
       all USB, MIDI, and hardware setup to the synth controller. */
    return synth_controller_main();
}

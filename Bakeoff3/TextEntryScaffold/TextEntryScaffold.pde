import java.util.Arrays;
import java.util.Collections;
import java.util.Random;

//COMBINED: original 2x2 ZoomBoard for the first letter of each word, original frequency keyboard for the rest.
//Needs data/next_char_freq.txt, same as the original FrequencyBasedSize sketch.

String[] phrases; //contains all of the phrases
int totalTrialNum = 2; //the total number of phrases to be tested - set this low for testing. Might be ~10 for the real bakeoff!
int currTrialNum = 0; // the current trial number (indexes into trials array above)
float startTime = 0; // time starts when the first letter is entered
float finishTime = 0; // records the time of when the final trial ends
float lastTime = 0; //the timestamp of when the last trial was completed
float lettersEnteredTotal = 0; //a running total of the number of letters the user has entered (need this for final WPM computation)
float lettersExpectedTotal = 0; //a running total of the number of letters expected (correct phrases)
float errorsTotal = 0; //a running total of the number of errors (when hitting next)
String currentPhrase = ""; //the current target phrase
String currentTyped = ""; //what the user has typed so far
final int DPIofYourDeviceScreen = 269; //Moto G Play (2021-2024): 6.5" 1600x720 = ~269 PPI. Check: the watch face should measure 1 inch with a ruler.
final float sizeOfInputArea = DPIofYourDeviceScreen*1; //aka, 1.0 inches square!
PImage watch;
PImage finger;

//===== Predictive keyboard =====
//Keys keep their QWERTY order but grow/shrink based on how likely they are to be typed next.
//Probabilities come from data/next_char_freq.txt (built by tools/build_next_char_freq.py).
final String ALPHABET = "abcdefghijklmnopqrstuvwxyz "; //index 26 = space, matches the columns in next_char_freq.txt
final String[] KEY_ROWS = {"qwertyuiop", "asdfghjkl", "zxcvbnm"};
final int SPACE_KEY = 26;
final int DELETE_KEY = 27;
final int NUM_KEYS = 28;
final int MAX_CONTEXT = 4;       //longest context in the frequency file, e.g. "^the" or "tion"
final float CONTEXT_WEIGHT = 0.85; //how much a longer context overrides the shorter one when blending
final float KEY_GAMMA = 0.6;     //<1 softens size differences so unlikely keys don't vanish
final float ROW_GAMMA = 0.6;
final float MIN_KEY_W = 0.055;   //fractions of sizeOfInputArea
final float MIN_ROW_H = 0.16;
final float DELETE_W = 0.22;
final float ANIM_SPEED = 0.4;    //fraction of the way to the new layout each frame

HashMap<String, float[]> nextCharFreq = new HashMap<String, float[]>();
float[] keyX = new float[NUM_KEYS], keyY = new float[NUM_KEYS], keyW = new float[NUM_KEYS], keyH = new float[NUM_KEYS]; //what is drawn and hit-tested
float[] tgtX = new float[NUM_KEYS], tgtY = new float[NUM_KEYS], tgtW = new float[NUM_KEYS], tgtH = new float[NUM_KEYS]; //where the keys are animating to
float[] keyProb = new float[NUM_KEYS];
int bestKey = -1;
boolean layoutInitialized = false;
int lastHitKey = -1;
int lastHitTime = 0;
PFont keyFont;
PFont uiFont;

//You can modify anything in here. This is just a basic implementation.
void setup()
{
  //noCursor();
  watch = loadImage("watchhand3smaller.png");
  //finger = loadImage("pngeggSmaller.png"); //not using this
  phrases = loadStrings("phrases2.txt"); //load the phrase set into memory
  Collections.shuffle(Arrays.asList(phrases), new Random()); //randomize the order of the phrases with no seed
  //Collections.shuffle(Arrays.asList(phrases), new Random(100)); //randomize the order of the phrases with seed 100; same order every time, useful for testing
 
  orientation(LANDSCAPE); //can also be PORTRAIT - sets orientation on android device
  fullScreen(); //fill the whole device screen (size(800, 800) only gave a fixed 800x800 canvas)
  keyFont = createFont("Arial Bold", 48); //created large so it stays crisp when scaled down per key
  uiFont = createFont("Arial", 20);
  textFont(uiFont); //set the font to arial 24. Creating fonts is expensive, so make difference sizes once in setup, not draw
  noStroke(); //my code doesn't use any strokes
  loadNextCharFreq();
}

//You can modify anything in here. This is just a basic implementation.
void draw()
{
  background(255); //clear background
  
   //check to see if the user finished. You can't change the score computation.
  if (finishTime!=0)
  {
    fill(0);
    textAlign(CENTER);
    text("Trials complete!",width/2,200); //output
    text("Total time taken: " + (finishTime - startTime),width/2,220); //output
    text("Total letters entered: " + lettersEnteredTotal,width/2,240); //output
    text("Total letters expected: " + lettersExpectedTotal,width/2,260); //output
    text("Total errors entered: " + errorsTotal,width/2,280); //output
    float wpm = (lettersEnteredTotal/5.0f)/((finishTime - startTime)/60000f); //FYI - 60K is number of milliseconds in minute
    text("Raw WPM: " + wpm,width/2,300); //output
    float freebieErrors = lettersExpectedTotal*.05; //no penalty if errors are under 5% of chars
    text("Freebie errors: " + nf(freebieErrors,1,3),width/2,320); //output
    float penalty = max(errorsTotal-freebieErrors, 0) * .5f;
    text("Penalty: " + penalty,width/2,340);
    text("WPM w/ penalty: " + (wpm-penalty),width/2,360); //yes, minus, because higher WPM is better
    return;
  }
  
  drawWatch(); //draw watch background
  fill(100);
  rect(width/2-sizeOfInputArea/2, height/2-sizeOfInputArea/2, sizeOfInputArea, sizeOfInputArea); //input area should be 1" by 1"
  

  if (startTime==0 & !mousePressed)
  {
    fill(128);
    textAlign(CENTER);
    text("Click to start time!", width/2, height/2-sizeOfInputArea); //display this messsage until the user clicks!
  }

  if (startTime==0 & mousePressed)
  {
    nextTrial(); //start the trials!
  }

  if (startTime!=0)
  {
    drawPhrases();

    //draw very basic next button
    fill(255, 0, 0);
    rect(width-200, height-200, 200, 200); //draw next button in the bottom-right corner
    fill(255);
    text("NEXT > ", width-150, height-150); //draw next label

    if (atWordStart())
      drawZoomBoard(); //first letter of a word: 2x2 ZoomBoard
    else
      drawKeyboard();  //rest of the word: frequency keyboard
  }
 
 
  //drawFinger(); //no longer needed as we'll be deploying to an actual touschreen device
}

boolean didMouseClick(float x, float y, float w, float h) //simple function to do hit testing
{
  return (mouseX > x && mouseX<x+w && mouseY>y && mouseY<y+h); //check to see if it is in button bounds
}

void mousePressed()
{
  if (startTime!=0 && finishTime==0) //ignore the "click to start" tap
  {
    if (atWordStart())
      zoomMousePressed(); //first letter of a word: 2x2 ZoomBoard
    else
    for (int k = 0; k < NUM_KEYS; k++)
    {
      if (didMouseClick(keyX[k], keyY[k], keyW[k], keyH[k])) //hit test what's on screen right now
      {
        if (k == DELETE_KEY)
        {
          if (currentTyped.length()>0)
            currentTyped = currentTyped.substring(0, currentTyped.length()-1);
        }
        else
          currentTyped += ALPHABET.charAt(k);
        lastHitKey = k;
        lastHitTime = millis();
        break;
      }
    }
  }

  //You are allowed to have a next button outside the 1" area
  if (didMouseClick(width-200, height-200, 200, 200)) //check if click is in next button
  {
    zoomed = false;
    nextTrial(); //if so, advance to next trial
  }
}


void nextTrial()
{
  if (currTrialNum >= totalTrialNum) //check to see if experiment is done
    return; //if so, just return

  if (startTime!=0 && finishTime==0) //in the middle of trials
  {
    System.out.println("==================");
    System.out.println("Phrase " + (currTrialNum+1) + " of " + totalTrialNum); //output
    System.out.println("Target phrase: " + currentPhrase); //output
    System.out.println("Phrase length: " + currentPhrase.length()); //output
    System.out.println("User typed: " + currentTyped); //output
    System.out.println("User typed length: " + currentTyped.length()); //output
    System.out.println("Number of errors: " + computeLevenshteinDistance(currentTyped.trim(), currentPhrase.trim())); //trim whitespace and compute errors
    System.out.println("Time taken on this trial: " + (millis()-lastTime)); //output
    System.out.println("Time taken since beginning: " + (millis()-startTime)); //output
    System.out.println("==================");
    lettersExpectedTotal+=currentPhrase.trim().length();
    lettersEnteredTotal+=currentTyped.trim().length();
    errorsTotal+=computeLevenshteinDistance(currentTyped.trim(), currentPhrase.trim());
  }

  //probably shouldn't need to modify any of this output / penalty code.
  if (currTrialNum == totalTrialNum-1) //check to see if experiment just finished
  {
    finishTime = millis();
    System.out.println("==================");
    System.out.println("Trials complete!"); //output
    System.out.println("Total time taken: " + (finishTime - startTime)); //output
    System.out.println("Total letters entered: " + lettersEnteredTotal); //output
    System.out.println("Total letters expected: " + lettersExpectedTotal); //output
    System.out.println("Total errors entered: " + errorsTotal); //output

    float wpm = (lettersEnteredTotal/5.0f)/((finishTime - startTime)/60000f); //FYI - 60K is number of milliseconds in minute
    float freebieErrors = lettersExpectedTotal*.05; //no penalty if errors are under 5% of chars
    float penalty = max(errorsTotal-freebieErrors, 0) * .5f;
    
    System.out.println("Raw WPM: " + wpm); //output
    System.out.println("Freebie errors: " + freebieErrors); //output
    System.out.println("Penalty: " + penalty);
    System.out.println("WPM w/ penalty: " + (wpm-penalty)); //yes, minus, becuase higher WPM is better
    System.out.println("==================");

    currTrialNum++; //increment by one so this mesage only appears once when all trials are done
    return;
  }

  if (startTime==0) //first trial starting now
  {
    System.out.println("Trials beginning! Starting timer..."); //output we're done
    startTime = millis(); //start the timer!
  } 
  else
    currTrialNum++; //increment trial number

  lastTime = millis(); //record the time of when this trial ended
  currentTyped = ""; //clear what is currently typed preparing for next trial
  currentPhrase = phrases[currTrialNum]; // load the next phrase!
  //currentPhrase = "abc"; // uncomment this to override the test phrase (useful for debugging)
}

//target phrase centered above the watch, with what's been typed directly underneath it.
//Typed characters are placed under the matching target character so they line up; mistakes show in red.
void drawPhrases()
{
  float textH = DPIofYourDeviceScreen*0.16;
  float top = height/2-sizeOfInputArea/2; //top of the 1" input area
  float targetY = top - textH*2.2;
  float typedY = top - textH*0.8;

  textSize(textH);
  float panelW = max(textWidth(currentPhrase), textWidth(currentTyped)) + textH*1.5;
  float panelTop = targetY - textH*2.3;
  fill(255, 235);
  rect(width/2 - panelW/2, panelTop, panelW, typedY + textH*0.5 - panelTop, textH*0.4); //backdrop so text reads over the wrist

  textAlign(CENTER, BASELINE);
  textSize(textH*0.7);
  fill(150);
  text("Phrase " + (currTrialNum+1) + " of " + totalTrialNum, width/2, targetY - textH*1.4);

  textSize(textH);
  textAlign(LEFT, BASELINE);
  float x0 = width/2 - textWidth(currentPhrase)/2;
  fill(110);
  text(currentPhrase, x0, targetY);

  float x = x0;
  for (int i = 0; i < currentTyped.length(); i++)
  {
    char c = currentTyped.charAt(i);
    boolean correct = i < currentPhrase.length() && currentPhrase.charAt(i) == c;
    if (i < currentPhrase.length())
      x = x0 + textWidth(currentPhrase.substring(0, i)); //line up under the target character
    if (correct)
      fill(20);
    else
    {
      fill(220, 40, 40);
      if (c == ' ') //make a wrong space visible
        rect(x, typedY - textH*0.15, textWidth(' '), textH*0.12);
    }
    text(c, x, typedY);
    x += textWidth(c);
  }
  fill(20);
  rect(x, typedY - textH*0.8, max(1, textH*0.06), textH*0.95); //cursor
  textSize(20);
}

//===== Predictive keyboard =====

//each line: context <tab> 27 counts (a..z, space). '^' in a context marks the start of a word.
void loadNextCharFreq()
{
  String[] lines = loadStrings("next_char_freq.txt");
  for (String line : lines)
  {
    String[] parts = split(line, '\t');
    if (parts.length != ALPHABET.length()+1)
      continue;
    float[] counts = new float[ALPHABET.length()];
    for (int i = 0; i < counts.length; i++)
      counts[i] = float(parts[i+1]);
    nextCharFreq.put(parts[0], counts);
  }
  println("Loaded " + nextCharFreq.size() + " next-character contexts");
}

//probability of each character (a..z, space) coming next, given what's been typed.
//Blends from no context up to the longest known context ending at the cursor, e.g. "" -> "q" -> "^q".
float[] predictNextChar(String typed)
{
  String ctx = "^" + typed.substring(typed.lastIndexOf(' ')+1); //only the current word matters
  float[] p = new float[ALPHABET.length()];
  for (int k = 0; k <= min(MAX_CONTEXT, ctx.length()); k++)
  {
    float[] counts = nextCharFreq.get(ctx.substring(ctx.length()-k));
    if (counts == null)
      break;
    float total = 0;
    for (float c : counts)
      total += c;
    if (total <= 0)
      break;
    float w = (k == 0) ? 1 : CONTEXT_WEIGHT;
    for (int i = 0; i < p.length; i++)
      p[i] = (1-w)*p[i] + w*counts[i]/total;
  }
  return p;
}

//sizes rows by how likely their keys are, then sizes keys within each row the same way
void computeTargetLayout()
{
  //start of a word = the ZoomBoard is showing, so every key gets the same size (4 equal rows)
  boolean uniform = atWordStart();
  float[] p = predictNextChar(currentTyped);
  if (uniform)
    Arrays.fill(p, 1);
  bestKey = uniform ? -1 : 0;
  for (int i = 0; i < p.length; i++)
  {
    keyProb[i] = uniform ? 0 : p[i];
    if (!uniform && p[i] > p[bestKey])
      bestKey = i;
  }
  keyProb[DELETE_KEY] = 0;

  float s = sizeOfInputArea;
  float x0 = width/2-s/2;
  float y0 = height/2-s/2;

  //row heights: 3 letter rows + the space/delete row
  float[] rowWeight = new float[4];
  for (int r = 0; r < 3; r++)
  {
    float mass = 0;
    for (char c : KEY_ROWS[r].toCharArray())
      mass += p[c-'a'];
    rowWeight[r] = pow(mass, ROW_GAMMA);
  }
  rowWeight[3] = pow(p[SPACE_KEY], ROW_GAMMA);
  if (uniform)
    Arrays.fill(rowWeight, 1);
  float[] rowH = distribute(rowWeight, s, MIN_ROW_H*s);

  float y = y0;
  for (int r = 0; r < 3; r++)
  {
    String row = KEY_ROWS[r];
    float[] w = new float[row.length()];
    for (int i = 0; i < w.length; i++)
      w[i] = pow(p[row.charAt(i)-'a'], KEY_GAMMA);
    float[] keyWidths = distribute(w, s, MIN_KEY_W*s);
    float x = x0;
    for (int i = 0; i < w.length; i++)
    {
      int k = row.charAt(i)-'a';
      setTarget(k, x, y, keyWidths[i], rowH[r]);
      x += keyWidths[i];
    }
    y += rowH[r];
  }
  setTarget(SPACE_KEY, x0, y, s*(1-DELETE_W), rowH[3]);
  setTarget(DELETE_KEY, x0+s*(1-DELETE_W), y, s*DELETE_W, rowH[3]);

  if (!layoutInitialized) //first frame: snap instead of animating in
  {
    arrayCopy(tgtX, keyX);
    arrayCopy(tgtY, keyY);
    arrayCopy(tgtW, keyW);
    arrayCopy(tgtH, keyH);
    layoutInitialized = true;
  }
}

//splits total into pieces: each gets minSize plus a share of the rest proportional to its weight
float[] distribute(float[] weights, float total, float minSize)
{
  float sum = 0;
  for (float w : weights)
    sum += w;
  float extra = total - minSize*weights.length;
  float[] out = new float[weights.length];
  for (int i = 0; i < weights.length; i++)
    out[i] = minSize + extra * (sum > 0 ? weights[i]/sum : 1.0/weights.length);
  return out;
}

void setTarget(int k, float x, float y, float w, float h)
{
  tgtX[k] = x;
  tgtY[k] = y;
  tgtW[k] = w;
  tgtH[k] = h;
}

void drawKeyboard()
{
  computeTargetLayout();
  for (int k = 0; k < NUM_KEYS; k++)
  {
    keyX[k] = lerp(keyX[k], tgtX[k], ANIM_SPEED);
    keyY[k] = lerp(keyY[k], tgtY[k], ANIM_SPEED);
    keyW[k] = lerp(keyW[k], tgtW[k], ANIM_SPEED);
    keyH[k] = lerp(keyH[k], tgtH[k], ANIM_SPEED);
  }

  float s = sizeOfInputArea;
  fill(18, 18, 22);
  rect(width/2-s/2, height/2-s/2, s, s);

  float gap = max(1, s*0.01);
  boolean flashing = millis()-lastHitTime < 120;
  for (int k = 0; k < NUM_KEYS; k++)
  {
    float x = keyX[k]+gap/2, y = keyY[k]+gap/2;
    float w = keyW[k]-gap, h = keyH[k]-gap;
    float shortSide = min(w, h);

    //likelier keys get a little brighter; the single most likely key is accented
    float t = sqrt(keyProb[k]);
    if (flashing && k == lastHitKey)
      fill(235);
    else if (k == bestKey && k == SPACE_KEY) //only call out space; letters are already sized by likelihood
      fill(10, 132, 255);
    else if (k == DELETE_KEY)
      fill(90, 40, 45);
    else
      fill(lerpColor(color(48, 48, 54), color(95, 95, 108), t));
    rect(x, y, w, h, shortSide*0.22);

    fill(flashing && k == lastHitKey ? 20 : 255);
    textFont(keyFont);
    textAlign(CENTER, CENTER);
    String label;
    if (k == SPACE_KEY)
      label = w > s*0.4 ? "space" : "_";
    else if (k == DELETE_KEY)
      label = "del";
    else
      label = str(ALPHABET.charAt(k));
    float ts = (k >= SPACE_KEY) ? min(h*0.45, w*0.28) : shortSide*0.7;
    textSize(max(5, ts));
    text(label, x+w/2, y+h/2 - textDescent()*0.25);
  }
  textFont(uiFont); //restore the regular UI font
  textAlign(LEFT, BASELINE);
}

//probably shouldn't touch this - should be same for all teams.
void drawWatch()
{
  float watchscale = DPIofYourDeviceScreen/138.0; //normalizes the image size
  pushMatrix();
  translate(width/2, height/2);
  scale(watchscale);
  imageMode(CENTER);
  image(watch, 0, 0);
  popMatrix();
}

//probably shouldn't touch this - should be same for all teams.
void drawFinger()
{
  float fingerscale = DPIofYourDeviceScreen/150f; //normalizes the image size
  pushMatrix();
  translate(mouseX, mouseY);
  scale(fingerscale);
  imageMode(CENTER);
  image(finger,52,341);
  if (mousePressed)
     fill(0);
  else
     fill(255);
  ellipse(0,0,5,5);

  popMatrix();
  }
  

//=========SHOULD NOT NEED TO TOUCH THIS METHOD AT ALL!==============
int computeLevenshteinDistance(String phrase1, String phrase2) //this computers error between two strings
{
  int[][] distance = new int[phrase1.length() + 1][phrase2.length() + 1];

  for (int i = 0; i <= phrase1.length(); i++)
    distance[i][0] = i;
  for (int j = 1; j <= phrase2.length(); j++)
    distance[0][j] = j;

  for (int i = 1; i <= phrase1.length(); i++)
    for (int j = 1; j <= phrase2.length(); j++)
      distance[i][j] = min(min(distance[i - 1][j] + 1, distance[i][j - 1] + 1), distance[i - 1][j - 1] + ((phrase1.charAt(i - 1) == phrase2.charAt(j - 1)) ? 0 : 1));

  return distance[phrase1.length()][phrase2.length()];
}

//===== Combining the two =====
//start of a word (nothing typed yet, or just typed a space) -> 2x2 ZoomBoard; otherwise -> frequency keyboard
boolean atWordStart() { return currentTyped.length() == 0 || currentTyped.endsWith(" "); }

// ================= SMART ZOOMBOARD (first letter of each word) =================
// Same look and layout as the frequency keyboard: unzoomed it IS the frequency keyboard's word-start layout
// (3 QWERTY rows + space/del, 4 equal rows, same colors), so the frequency keyboard animates straight out of it.
// Tap 1: every letter is scored by (how close the tap is to it) x (how often words start with it).
//        If one letter is clearly the winner it's typed right away - no zoom stop.
//        Otherwise it zooms to the 4 likeliest letters (QWERTY order, likeliest is brighter).
// Tap 2: tap the big letter. While zoomed, the bottom row is one full-width BACK key.
// Brighter keys on the unzoomed board are common word starts - those are the ones that usually go through in one tap.
final float TOUCH_SIGMA_X = 0.05;  //assumed finger wobble, fraction of the 1" area (~half a key wide)
final float TOUCH_SIGMA_Y = 0.08;  //(~1/3 of a row tall)
final float AUTO_COMMIT = 0.85;    //type directly if the best letter is at least this likely, else zoom. Lower = fewer zooms, more mistakes
boolean zoomed = false;
char[][] zoomKeys = new char[2][2];   //[row][col] letters shown while zoomed
float[][] zoomProb = new float[2][2];
int directCount = 0, zoomCount = 0;   //printed to the console to help tune AUTO_COMMIT

//one key in the frequency keyboard's style: rounded, small gap, bold white label
void styledKey(String label, float x, float y, float w, float h, color bg, color fg)
{
  float gap = max(1, sizeOfInputArea*0.01);
  x += gap/2;
  y += gap/2;
  w -= gap;
  h -= gap;
  float shortSide = min(w, h);
  fill(bg);
  rect(x, y, w, h, shortSide*0.22);

  fill(fg);
  textFont(keyFont);
  textAlign(CENTER, CENTER);
  float ts = label.length() > 1 ? min(h*0.45, w*0.28) : shortSide*0.7;
  textSize(max(5, ts));
  text(label, x+w/2, y+h/2 - textDescent()*0.25);
}

void drawZoomBoard()
{
  computeTargetLayout(); //uniform at word start
  arrayCopy(tgtX, keyX); //keys sit exactly here, so the frequency keyboard animates from this layout
  arrayCopy(tgtY, keyY);
  arrayCopy(tgtW, keyW);
  arrayCopy(tgtH, keyH);

  float s = sizeOfInputArea;
  float x0 = width/2-s/2, y0 = height/2-s/2;
  float rowH = s/4;

  fill(18, 18, 22);
  rect(x0, y0, s, s);

  boolean flashing = millis()-lastHitTime < 120;
  if (!zoomed)
  {
    float[] prior = predictNextChar(currentTyped);
    for (int k = 0; k < NUM_KEYS; k++)
    {
      boolean flash = flashing && k == lastHitKey;
      color bg;
      if (flash)
        bg = color(235);
      else if (k == DELETE_KEY)
        bg = color(90, 40, 45);
      else if (k == SPACE_KEY)
        bg = color(48, 48, 54);
      else
        bg = lerpColor(color(48, 48, 54), color(95, 95, 108), sqrt(prior[k])*2); //common word starts are brighter
      String label = k == SPACE_KEY ? "space" : k == DELETE_KEY ? "del" : str(ALPHABET.charAt(k));
      styledKey(label, keyX[k], keyY[k], keyW[k], keyH[k], bg, flash ? color(20) : color(255));
    }
  }
  else
  {
    float zw = s/2, zh = rowH*1.5; //2x2 fills the 3 letter rows
    float best = max(max(zoomProb[0][0], zoomProb[0][1]), max(zoomProb[1][0], zoomProb[1][1]));
    for (int j = 0; j < 2; j++)
      for (int i = 0; i < 2; i++)
      {
        color bg = zoomProb[j][i] == best ? color(95, 95, 108) : color(48, 48, 54);
        styledKey(str(zoomKeys[j][i]), x0 + i*zw, y0 + j*zh, zw, zh, bg, color(255));
      }
    styledKey("back", x0, y0 + 3*rowH, s, rowH, color(10, 132, 255), color(255));
  }
  textFont(uiFont); //restore the regular UI font
  textAlign(LEFT, BASELINE);
}

//chance of each letter a..z given a tap at (lx, ly) inside the 1" area: touch closeness x word-start frequency
float[] letterPosterior(float lx, float ly)
{
  float s = sizeOfInputArea, rowH = s/4;
  float[] prior = predictNextChar(currentTyped);
  float[] post = new float[26];
  float total = 0;
  for (int r = 0; r < 3; r++)
  {
    String row = KEY_ROWS[r];
    float kw = s/row.length();
    for (int c = 0; c < row.length(); c++)
    {
      int k = row.charAt(c)-'a';
      float dx = (lx - (c+0.5)*kw) / (TOUCH_SIGMA_X*s);
      float dy = (ly - (r+0.5)*rowH) / (TOUCH_SIGMA_Y*s);
      post[k] = (prior[k] + 1e-4) * exp(-0.5*(dx*dx + dy*dy)); //+1e-4 so rare letters are never impossible
      total += post[k];
    }
  }
  for (int k = 0; k < 26; k++)
    post[k] /= total;
  return post;
}

//QWERTY position of a letter as row*100 + column, for keeping the zoomed letters in keyboard order
int qwertyOrder(char c)
{
  for (int r = 0; r < 3; r++)
    if (KEY_ROWS[r].indexOf(c) >= 0)
      return r*100 + KEY_ROWS[r].indexOf(c);
  return 0;
}

void typeFirstLetter(char c)
{
  currentTyped += c;
  zoomed = false;
  lastHitKey = c-'a'; //flashes on the frequency keyboard that appears next
  lastHitTime = millis();
}

void zoomMousePressed()
{
  float s = sizeOfInputArea;
  float x0 = width/2-s/2, y0 = height/2-s/2;
  if (!didMouseClick(x0, y0, s, s)) return; //ignore taps outside the 1" area

  float lx = mouseX-x0, ly = mouseY-y0;
  float rowH = s/4;

  if (ly >= 3*rowH) //bottom row
  {
    if (zoomed)
    {
      zoomed = false; //whole row is BACK
      return;
    }
    if (lx >= s*(1-DELETE_W))
    {
      if (currentTyped.length() > 0)
        currentTyped = currentTyped.substring(0, currentTyped.length()-1);
      lastHitKey = DELETE_KEY;
    }
    else
    {
      currentTyped += " ";
      lastHitKey = SPACE_KEY;
    }
    lastHitTime = millis();
    return;
  }

  if (!zoomed)
  {
    float[] post = letterPosterior(lx, ly);
    int[] order = new int[26]; //letters sorted likeliest first (plain loops - Android mode can't compile lambdas)
    for (int k = 0; k < 26; k++)
      order[k] = k;
    for (int a = 0; a < 26; a++)
      for (int b = a+1; b < 26; b++)
        if (post[order[b]] > post[order[a]])
        {
          int tmp = order[a];
          order[a] = order[b];
          order[b] = tmp;
        }

    if (post[order[0]] >= AUTO_COMMIT) //confident: no zoom stop
    {
      directCount++;
      println("direct '" + char('a'+order[0]) + "' p=" + nf(post[order[0]], 1, 2) + "  (direct " + directCount + ", zoomed " + zoomCount + ")");
      typeFirstLetter(char('a'+order[0]));
      return;
    }

    //not sure: zoom to the top 4, laid out in QWERTY order so they sit roughly where they are on the keyboard
    int[] top = Arrays.copyOf(order, 4);
    for (int a = 0; a < 4; a++)
      for (int b = a+1; b < 4; b++)
        if (qwertyOrder(char('a'+top[b])) < qwertyOrder(char('a'+top[a])))
        {
          int tmp = top[a];
          top[a] = top[b];
          top[b] = tmp;
        }
    for (int n = 0; n < 4; n++)
    {
      zoomKeys[n/2][n%2] = char('a'+top[n]);
      zoomProb[n/2][n%2] = post[top[n]];
    }
    zoomCount++;
    println("zoomed, best '" + char('a'+order[0]) + "' p=" + nf(post[order[0]], 1, 2) + "  (direct " + directCount + ", zoomed " + zoomCount + ")");
    zoomed = true;
  }
  else
  {
    int j = constrain(int(ly/(rowH*1.5)), 0, 1);
    int i = constrain(int(lx/(s/2)), 0, 1);
    typeFirstLetter(zoomKeys[j][i]);
  }
}

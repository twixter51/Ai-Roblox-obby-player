# One-gap Roblox PPO demo

The PPO model trains in Gymnasium. During a Studio playtest, the NPC sends its current state to FastAPI and uses the action returned by the trained model. The Studio script moves the rig using the same fixed-step jump and landing rules as the Python course.

## Quick start without Roblox (For professor)

Use Python 3.13 (the version used for testing). The included checkpoint lets you run the trained PPO agent without setting up Roblox Studio, starting a server, or retraining. The packages are in [requirements.txt](requirements.txt). The first install can take a few minutes because it downloads PyTorch.

From the folder containing this README, run in PowerShell:

```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
.\.venv\Scripts\python.exe evaluate.py --demo
```

On macOS or Linux, use `.venv/bin/python` in place of `.\.venv\Scripts\python.exe`.

The terminal shows the agent's position, height, and action on each step. The included checkpoint should finish in **13 steps** with **+9.88 reward**. Run `evaluate.py` without `--demo` to compare PPO with the random and handwritten baselines.

To reproduce training, run `.\.venv\Scripts\python.exe train.py --steps 20000 --seed 42`. This saves a new checkpoint and writes episode rewards and lengths to `obby_ppo.monitor.csv`. Restart Uvicorn if it was running so it can load the new checkpoint.

## Code map

| File | Role |
| --- | --- |
| [obby_env.py](obby_env.py) | Gymnasium environment with one gap, three actions, and finish, fall, and time-limit outcomes |
| [train.py](train.py) | Trains and saves the PPO policy |
| [evaluate.py](evaluate.py) | Compares PPO with random actions and a handwritten jump rule |
| [server.py](server.py) | Converts five NPC observations into a PPO action at `POST /policy` |
| [obby_demo.server.luau](obby_demo.server.luau) | Creates the course and NPC, sends observations, and applies the returned actions |

## Optional Roblox Studio demo

Start the local inference server from the project folder in PowerShell:

```powershell
.\.venv\Scripts\python.exe -m uvicorn server:app --host 127.0.0.1 --port 8000
```

1. Open a blank Baseplate place in Studio.
2. Enable **Allow HTTP Requests** in **Experience Settings → Security**.
3. Create a **Script** under **ServerScriptService** and paste in `obby_demo.server.luau`. The script creates both platforms, the finish line, and the NPC when the playtest starts.
4. Click **Play** in Studio. In Explorer, look for **Workspace → OneGapDemo**. Select **ObbyNPC** and press **F** with the viewport focused to frame it if needed.
5. Open **Output** to see whether the NPC finished, fell, timed out, or could not reach the API. The Python terminal should show `POST /policy` requests.

Stop the playtest to reset. To compare controllers, change `MODE` at the top of the script to `"rule"` or `"random"` and click Play again. The random controller runs entirely inside Roblox and can also help check that the course appears.

### Use your own platforms

Put two anchored, unrotated block Parts named `Start` and `Goal` directly in Workspace. Align them along X or Z with level tops and a gap between them. The script will use their actual positions and sizes to place the NPC and finish marker. For the trained layout, use a 3-stud gap, a start at least 9 studs long, and a goal at least 8 studs long along the travel direction. The NPC spawns 8 studs before the edge when there is room. You can move the pair anywhere in the place. Different gap widths may need retraining.

If Studio cannot reach the API, check that Uvicorn is running on port 8000. If Studio rejects the loopback address, try `http://localhost:8000` in `API_URL`. The default setup is for a local Studio playtest. A published game needs its own reachable API URL.

## Results

Over 100 evaluation episodes on the fixed simulated course, PPO and the jump rule each completed 100%, with a mean reward of 9.88. Random actions completed 15%, with a mean reward of -7.13. A local HTTP test also completed the simulated course in 13 decisions through `/policy`. These results cover the one-gap simulation. Verify the Studio integration separately in a local playtest.

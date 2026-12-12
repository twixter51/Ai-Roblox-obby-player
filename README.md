# Roblox obby PPO demo

The PPO model trains in Gymnasium on courses with one, two, and then four gaps, with individual widths from 1 to 5 studs. During a Studio playtest, the script measures the placed platforms and sends the distance to the next edge and its gap width alongside the NPC's movement state. Roblox Humanoid movement applies the actions returned by FastAPI.

## Quick start without Roblox (For professor)

Use Python 3.13 (the version used for testing). The included checkpoint lets you run the trained PPO agent without setting up Roblox Studio, starting a server, or retraining. The packages are in [requirements.txt](requirements.txt). The first install can take a few minutes because it downloads PyTorch.

From the folder containing this README, run in PowerShell:

```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
.\.venv\Scripts\python.exe evaluate.py --demo
or
python -m uvicorn server:app (Roblox)
```

On macOS or Linux, use `.venv/bin/python` in place of `.\.venv\Scripts\python.exe`.

The terminal shows the agent's position, height, and action on each step across four 5-stud gaps by default. Run `evaluate.py` without `--demo` to compare PPO with the random and handwritten baselines across seeded layouts. Use `--gaps 1 --gap 3` for the original one-gap layout.

To reproduce training, run `.\.venv\Scripts\python.exe train.py --steps 30000 --gaps 4 --seed 42`. Training starts with simulated jump demonstrations and then fine-tunes the policy with PPO. The rewards encourage landing past each gap and finishing the course, and penalize early jumps, falls, and timeouts. The script saves a checkpoint and writes PPO episode rewards and lengths to `obby_ppo.monitor.csv`. Restart Uvicorn if it was running so it can load the new checkpoint.

## Code map

| File | Role |
| --- | --- |
| [obby_env.py](obby_env.py) | Gymnasium environment with variable gaps and three movement actions |
| [train.py](train.py) | Trains and saves the PPO policy |
| [evaluate.py](evaluate.py) | Compares PPO with random actions and a handwritten jump rule |
| [server.py](server.py) | Converts six inputs, including gap width, into a PPO action at `POST /policy` |
| [obby_demo.server.luau](obby_demo.server.luau) | Reads the Studio course, spawns the NPC, and applies the returned actions |

## Optional Roblox Studio demo

Start the local inference server from the project folder in PowerShell:

```powershell
.\.venv\Scripts\python.exe -m uvicorn server:app --host 127.0.0.1 --port 8000
```

1. Open your obby in Studio. Add the platforms described below and put a rig named `npc` directly in Workspace.
2. Enable **Allow HTTP Requests** in **Experience Settings → Security**.
3. Create a **Script** under **ServerScriptService** and paste in `obby_demo.server.luau`. The script clones the rig onto the start platform and creates a finish marker.
4. Click **Play** in Studio. In Explorer, look under **Workspace → OneGapDemo** for the cloned `npc`. Select it and press **F** with the viewport focused to frame it if needed.
5. Open **Output** to see whether the NPC finished, fell, timed out, or could not reach the API. The Python terminal should show `POST /policy` requests.

Stop the playtest to reset. To compare controllers, change `MODE` at the top of the script to `"rule"` or `"random"` and click Play again. The random controller runs entirely inside Roblox and can also help check that the course appears.

### Use your own platforms

Put two anchored, unrotated block Parts named `Start` and `Goal` inside a folder named `ObbyPlatforms` directly under Workspace. Align them along X or Z with level tops. For the 5-stud test, leave 5 studs between their facing edges. Two 10-stud blocks need centers 15 studs apart. Use a start at least 9 studs long and a goal at least 8 studs long in the travel direction. The NPC spawns 8 studs before the edge when there is room.

Intermediate plates can sit directly in Workspace or in a folder named `ObbyPlatforms`. They must be anchored, collidable, unrotated block parts with the same top height as `Start` and must cross the NPC's straight path. The script prints the number of detected gaps. For the five-plate layout, expect four gaps.

If Studio cannot reach the API, check that Uvicorn is running on port 8000. If Studio rejects the loopback address, try `http://localhost:8000` in `API_URL`. The default setup is for a local Studio playtest. A published game needs its own reachable API URL.

## Results

Over 200 seeded four-gap layouts, PPO finished all 200 runs, the handwritten jump rule finished 26%, and random actions finished none. The checkpoint also cleared four consecutive 5-stud gaps in 53 decisions. These results are from the Python simulation. The native Roblox movement needs a separate Studio playtest.

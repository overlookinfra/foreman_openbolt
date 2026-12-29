# Architecture

This document describes how the `foreman_openbolt` code base is organized and how its parts work together. It is written for developers who are new to the code.

Related documents:

- [Usage](usage.md): the UI from a user's point of view
- [API](api.md): the REST API for scripts and other external consumers
- [Development](development.md): linters, tests, and package builds
- [Releasing](releasing.md): the release process

## Overview

Running a Bolt task from Foreman involves 4 components.

| Component | Runs on | Role |
|---|---|---|
| React pages | Browser | The launch form, the job view, and the job history. The source is in [`webpack/`](../webpack). |
| `foreman_openbolt` | Foreman server | The Rails engine in this repository. It serves the pages and the JSON endpoints, stores every job in the Foreman database, and polls the smart proxy for the status of running jobs. |
| [`smart_proxy_openbolt`](https://github.com/overlookinfra/smart_proxy_openbolt) | Smart proxy | A smart proxy plugin in its own repository. It lists the available tasks and runs the `bolt` command. |
| [OpenBolt](https://github.com/OpenVoxProject/openbolt) | Smart proxy | The `bolt` command line tool. It connects to the targets over SSH, WinRM, or Choria and runs the task on them. |

```
  Browser (React pages)                  API clients
     |              |                         |
     | pages        | data                    | data
     |              +---------+---------------+
     | /foreman_openbolt/     | /api/v2/openbolt/
     v                        v
+----------------------------------------------------------------+
| Foreman server with the foreman_openbolt plugin                |
|                                                                |
|   UI controller      API controllers                           |
|   (pages only)         |        |                              |
|                        |        v                              |
|                        |     Services ---> Background actions  |
|                        |        |              |         |     |
|                        +--------+-> TaskJob <--+         |     |
|                        |          (database)             |     |
|                        +-> ProxyAPI::Openbolt <----------+     |
|                                    |                           |
+------------------------------------|---------------------------+
                                     | HTTPS /openbolt/...
                                     v
+----------------------------------------------------------------+
| Smart proxy with the smart_proxy_openbolt plugin               |
|                                                                |
|   HTTP API ---> job queue ---> worker threads ---> bolt        |
|                                                     |          |
+-----------------------------------------------------|----------+
                                                      | SSH, WinRM, or Choria
                                                      v
                                                   Targets
```

Foreman does not run OpenBolt itself. The browser sends all of its requests to Foreman, and only Foreman sends requests to the smart proxy.

The code and the documents use these terms:

| Term | Meaning |
|---|---|
| Task | A Bolt task, which is an executable file with metadata that describes its parameters. The smart proxy lists the tasks that OpenBolt finds for the smart proxy's `environment_path` setting. |
| Target | A host that a task runs on. |
| Parameter | An input of a task, as defined in the task's metadata. |
| Option | A flag of the `bolt` command, such as `transport` or `user`. The options are the same for every task. |
| Job | A run of a task on a list of targets. The smart proxy issues the job ID when it accepts the run. |
| OpenBolt feature | The smart proxy feature that marks a smart proxy as able to run tasks. The launch form lists only the smart proxies that have it. |

## How a Task Run Works

1. The user opens **OpenBolt > Launch Task**. The form loads the smart proxies that have the OpenBolt feature.
2. The user selects a smart proxy. The form requests the task list and the option metadata from Foreman. Foreman fetches both from the smart proxy and adds the defaults from its own OpenBolt settings to the option metadata.
3. The user selects a task, fills in the parameters and the options, and selects the targets. The form resolves the selected hosts, host groups, and search query to a list of host names.
4. The form sends the launch request to Foreman.
5. Foreman checks the request and sends it to the smart proxy. The smart proxy validates the request, adds a job to its queue, and returns a job ID. It does not wait for the task to run.
6. Foreman creates a `TaskJob` row with the status `pending` and schedules the `PollTaskStatus` background action. Then it returns the job ID to the browser.
7. The browser opens the Task Execution page for the job ID. The page requests the job status from Foreman every 5 seconds.
8. A worker thread on the smart proxy runs `bolt task run`. When the command exits, the smart proxy writes the result to a file.
9. In the background, `PollTaskStatus` requests the job status from the smart proxy every 5 seconds and updates the row. Once the smart proxy reports `success`, `failure`, or `exception`, the action fetches the result and stores the status, the command, the result, and the log in the row.
10. `PollTaskStatus` then schedules the `CleanupProxyArtifacts` background action, which deletes the result file on the smart proxy.
11. The Task Execution page receives the completed status with its next request. It requests the result once and displays it.
12. The Task History page lists the rows of the same table.

The endpoints that return a job's status, a job's result, and the job list read only the Foreman database. The requests that reach the smart proxy are the task list, the task reload, the option metadata, the launch, and the requests of the 2 background actions.

## Repository Layout

```
app/controllers/        UI controller and API controllers
app/lib/actions/        Background actions
app/models/             TaskJob model
app/services/           Services for the launch and for the option defaults
app/views/              The view that contains the mount point for the React pages
config/routes.rb        Page routes and API routes
db/migrate/             Migrations for the openbolt_task_jobs table
db/seeds.d/             Seed that creates the OpenBolt smart proxy feature
lib/foreman_openbolt/   Engine, plugin registration, and version
lib/proxy_api/          HTTP client for the smart proxy
lib/tasks/              Rake tasks that are available in a Foreman install
locale/                 Translation files
webpack/                React pages, Jest mocks, and JavaScript tests
test/unit/              Ruby unit tests and the containers that run them
test/acceptance/        Browser and API tests against a full Foreman install
rakelib/                Rake tasks for linting, testing, building, and releasing
docs/                   Documentation
ext/                    Screenshots for the documentation
```

## Backend

### Layers

The backend is split into layers. The arrows show which layers a layer calls.

```
React pages and API clients
  |
  v
API controllers               app/controllers/api/v2/
  |
  +--> Services               app/services/foreman_openbolt/
  |      |
  |      +--> Smart proxy client, model, and background actions
  |
  +--> Smart proxy client     lib/proxy_api/
  |
  +--> Model                  app/models/foreman_openbolt/

Background actions            app/lib/actions/foreman_openbolt/
  |
  +--> Smart proxy client and model

UI controller                 app/controllers/foreman_openbolt/
```

The code follows these rules:

- An API action reads the request, calls a service, the smart proxy client, or the model, and renders the response. It contains no step of a launch.
- A service is a plain Ruby class or module. It takes values, returns values, and raises its own errors. It does not use the request or the response.
- The model validates its data and has helpers that read or map its own columns. It sends no request to the smart proxy and starts no background action.
- Each controller contains its own actions. The API controllers share code through a base class, which has no action.
- The UI controller only renders pages. The React pages get their data from the API controllers, like every other API client.

### Plugin Registration

[`lib/foreman_openbolt/engine.rb`](../lib/foreman_openbolt/engine.rb) defines the Rails engine and registers the plugin with Foreman. The registration declares:

- The minimum Foreman version.
- The settings of the `OpenBolt` category, with 1 setting per OpenBolt option. See [Options and Settings](#options-and-settings).
- The JavaScript file that Foreman loads on every page. See [Entry Points](#entry-points).
- The `execute_openbolt` permission. It covers every action of the UI controller and of both API controllers.
- The `OpenBolt Executor` role, which contains `execute_openbolt` and Foreman's `view_smart_proxies` permission.
- The **OpenBolt** menu with the entries **Launch Task** and **Task History**.

The engine also adds the plugin's migrations to Foreman's migration paths and loads the plugin's seed when `db:seed` runs. The [seed](../db/seeds.d/001_add_openbolt_feature.rb) creates the `OpenBolt` smart proxy feature. The [`openbolt:refresh_proxies`](../lib/tasks/foreman_openbolt_tasks.rake) rake task refreshes the features of every smart proxy and prints which of them have the OpenBolt feature.

### Controllers and Routes

[`config/routes.rb`](../config/routes.rb) defines the page routes under `/foreman_openbolt` and the API routes under `/api/v2/openbolt`.

[`ForemanOpenbolt::TaskController`](../app/controllers/foreman_openbolt/task_controller.rb) is the UI controller. It has the page actions `page_launch_task`, `page_task_execution`, and `page_task_history`. All 3 render the same [view](../app/views/foreman_openbolt/react_page.html.erb), which contains only the mount point for the React pages.

The API controllers are in [`app/controllers/api/v2/`](../app/controllers/api/v2):

| Controller | Content |
|---|---|
| [`OpenboltTasksController`](../app/controllers/api/v2/openbolt_tasks_controller.rb) | The actions that need a smart proxy: task list, task reload, option metadata, and launch. |
| [`OpenboltJobsController`](../app/controllers/api/v2/openbolt_jobs_controller.rb) | The actions that read jobs from the database: status, result, and the paginated job list. |
| [`OpenboltBaseController`](../app/controllers/api/v2/openbolt_base_controller.rb) | The base class of the other 2, with the error handlers and the smart proxy lookup. |

The apipie description above each API action is the source of the API reference.

| Action | Route | Request to the smart proxy |
|---|---|---|
| `tasks` | `GET smart_proxies/:smart_proxy_id/tasks` | `GET /openbolt/tasks` |
| `reload_tasks` | `POST smart_proxies/:smart_proxy_id/tasks/reload` | `GET /openbolt/tasks/reload` |
| `task_options` | `GET smart_proxies/:smart_proxy_id/tasks/options` | `GET /openbolt/tasks/options` |
| `launch_task` | `POST launch/task` | `POST /openbolt/launch/task` |
| `job_status` | `GET jobs/:job_id/status` | None |
| `job_result` | `GET jobs/:job_id/result` | None |
| `jobs` | `GET jobs` | None |

The routes in the table are relative to `/api/v2/openbolt`.

Access control has 2 parts:

- Every action requires the `execute_openbolt` permission.
- The actions that take a smart proxy look it up among the smart proxies that the user is allowed to view. These actions also require Foreman's `view_smart_proxies` permission.

Jobs are not scoped to the user who launched them. Every user with `execute_openbolt` can read every job.

An API request from a browser extends the session of the user. This includes the status requests of the Task Execution page, so a user who watches a running job stays logged in.

### Services

The services are in [`app/services/foreman_openbolt/`](../app/services/foreman_openbolt):

| Service | Content |
|---|---|
| [`JobLauncher`](../app/services/foreman_openbolt/job_launcher.rb) | The launch: the checks, the request to the smart proxy, the `TaskJob` row, and the start of `PollTaskStatus`. After a successful launch, it also reads the task list to store the description of the task with the job. |
| [`OptionDefaults`](../app/services/foreman_openbolt/option_defaults.rb) | The option defaults from the Foreman settings and the handling of encrypted values. See [Options and Settings](#options-and-settings). |

### Error Responses

Every error response of the plugin has the body `{ "error": { "message": "..." } }`.

| Status | Cause |
|---|---|
| 400 | A required value is missing or blank. This applies to `smart_proxy_id`, `job_id`, the task name, and the targets. |
| 400 | The smart proxy rejected the launch, for example because the task or a parameter is unknown. |
| 400 | An option was sent with the encrypted placeholder, and Foreman has no saved value for that option. |
| 404 | The smart proxy does not exist, the user is not allowed to view it, or the job does not exist. |
| 500 | The smart proxy accepted the launch, and Foreman then failed to store the job or to schedule the polling. The task still runs on the smart proxy. |
| 502 | The smart proxy could not be reached, returned an invalid response, or reported an error for a request other than a launch. |

The services contain the error classes of a launch. The handlers in `OpenboltBaseController` turn these errors and the errors of the [smart proxy client](#the-smart-proxy-client) into responses. Foreman's API base controller handles every other exception, by default with the status 500 and the message of the exception.

### The TaskJob Model

[`ForemanOpenbolt::TaskJob`](../app/models/foreman_openbolt/task_job.rb) is the only model. It maps to the `openbolt_task_jobs` table. The primary key is `job_id`, the string that the smart proxy issued for the job.

| Columns | Content |
|---|---|
| `job_id`, `smart_proxy_id` | The job and the smart proxy that runs it. |
| `task_name`, `task_description` | The task and the description from its metadata. |
| `targets`, `host_groups` | JSON arrays of names. `host_groups` records the host groups that were selected in the launch form. Only `targets` is sent to the smart proxy. |
| `task_parameters`, `openbolt_options` | JSON objects from the launch request. The values of encrypted options are stored as `*****`. Task parameters are stored unchanged. See [Sensitive values in task parameters](api.md#sensitive-values-in-task-parameters). |
| `status`, `submitted_at`, `completed_at` | The progress of the job. |
| `command`, `result`, `log` | The `bolt` command line, the result, and the log output, as returned by the smart proxy. |

The statuses of a job are:

| Status | Meaning | Completed |
|---|---|---|
| `pending` | The job waits for a worker thread on the smart proxy. | No |
| `running` | The `bolt` command is running. | No |
| `success` | The command exited with code 0. | Yes |
| `failure` | The command exited with code 1. OpenBolt returns this code when the task failed on 1 or more targets. | Yes |
| `exception` | The command exited with a code above 1, or its output could not be parsed. Foreman also sets this status when it cannot poll the job to completion. | Yes |
| `invalid` | The status that the smart proxy returns for a job ID that it does not know. | Yes |

The statuses are defined in 3 places: in the smart proxy plugin, in `TaskJob`, and in [`constants.js`](../webpack/src/Components/common/constants.js) for the React pages.

The model has 1 callback, which sets `completed_at` when the status changes to a completed status.

`kind` returns `task`. The job responses include it as the discriminator that is described in [API](api.md#response-shape).

### The Smart Proxy Client

[`ProxyAPI::Openbolt`](../lib/proxy_api/openbolt.rb) contains every request that the plugin sends to the `/openbolt` API of the smart proxy. It extends Foreman's `ProxyAPI::Resource`, which provides the HTTP client that Foreman uses for all smart proxies.

| Method | Request to the smart proxy |
|---|---|
| `tasks`, `fetch_tasks` | `GET /openbolt/tasks` |
| `reload_tasks` | `GET /openbolt/tasks/reload` |
| `openbolt_options` | `GET /openbolt/tasks/options` |
| `launch_task` | `POST /openbolt/launch/task` |
| `job_status` | `GET /openbolt/job/:id/status` |
| `job_result` | `GET /openbolt/job/:id/result` |
| `delete_job_artifacts` | `DELETE /openbolt/job/:id/artifacts` |

The smart proxy plugin reports its own errors as a JSON body of the form `{"error": {"message": "..."}}` with the HTTP status 200. The client raises 2 kinds of errors:

- `ProxyAPI::ProxyException` for a failed request, such as a connection or TLS error, and for a response that is not valid JSON. `PollTaskStatus` retries after this kind of error.
- `ProxyAPI::Openbolt::ProxyReportedError` for an error body. It is a subclass of `ProxyException`. The error is final, so `PollTaskStatus` does not retry after it.

`launch_task` is the exception. It returns the error body to its caller, and `JobLauncher` raises a `LaunchError` for that body.

### Background Actions

The plugin depends on [foreman-tasks](https://github.com/theforeman/foreman-tasks), which runs Dynflow actions outside of the web requests. The plugin has 2 actions in [`app/lib/actions/foreman_openbolt/`](../app/lib/actions/foreman_openbolt).

[`PollTaskStatus`](../app/lib/actions/foreman_openbolt/poll_task_status.rb) is scheduled once for every launched job. Each run of the action does the following:

1. It finishes if the `TaskJob` row is missing or already has a completed status.
2. It requests the job status from the smart proxy.
3. If the job is not completed, it stores the status and suspends itself. A timer resumes the action after `POLL_INTERVAL`, which is 5 seconds.
4. If the status is `invalid`, it stores the status and finishes. The smart proxy does not know the job, so it has no result for it.
5. If the job is completed with another status, it fetches the result, stores it in the row, schedules `CleanupProxyArtifacts`, and finishes.

In step 5, the action fetches the result before it stores the completed status. If the result request fails with a connection error, the next run requests the result again.

The action sets the status of the row to `exception` in these cases:

- The smart proxy record no longer exists in Foreman.
- The smart proxy reports an error for the job or returns a response without a status.
- More than `RETRY_LIMIT` runs in a row fail for another reason, such as a smart proxy that cannot be reached. The limit is 60 runs.

There is no limit on the time that a job can stay `pending` or `running` on the smart proxy.

[`CleanupProxyArtifacts`](../app/lib/actions/foreman_openbolt/cleanup_proxy_artifacts.rb) asks the smart proxy to delete the result file of a job. `PollTaskStatus` schedules it only after the result or the log of a completed job is saved, because the file is the only other copy of both. A failed cleanup is logged and is not retried.

foreman-tasks lists the runs of both actions on its tasks page at `/foreman_tasks/tasks`. The actions are named "Poll OpenBolt task execution status" and "Cleanup OpenBolt task artifacts". `PollTaskStatus` also records its log lines in the output of the action.

### Options and Settings

The OpenBolt options are defined in 2 places, and the 2 definitions have to match:

- `OPENBOLT_OPTIONS` in the smart proxy's [`main.rb`](https://github.com/overlookinfra/smart_proxy_openbolt/blob/main/lib/smart_proxy_openbolt/main.rb) defines the type, the transports, the description, and the `sensitive` flag of every option. The smart proxy validates launch requests against it and returns it as the option metadata.
- The settings in [`engine.rb`](../lib/foreman_openbolt/engine.rb) let an administrator save a default value for every option. A setting has the name of its option with the prefix `openbolt_`, for example `openbolt_transport`.

[`OptionDefaults`](../app/services/foreman_openbolt/option_defaults.rb) combines both. For the `task_options` action, it adds a `default` to the metadata of every option whose setting has a value.

The values of encrypted settings, such as `openbolt_password`, are handled separately:

- The saved value is never sent to the browser. When a value is saved, the `default` of the option is the placeholder `[Use saved encrypted default]`.
- The launch form sends the placeholder back when the user leaves the field unchanged. `merge_encrypted` then replaces the placeholder with the saved value before the request goes to the smart proxy.
- `scrub_for_storage` replaces the values of these options with `*****` before the job is stored.
- The smart proxy replaces the values of `sensitive` options with `*****` in its log, in the command line that it reports, and in the output of the command.

The option metadata also lists the transports that each option applies to. The launch form shows and submits only the options that apply to the selected transport.

## Frontend

The React code is in [`webpack/`](../webpack). It uses the libraries that Foreman provides to plugins, mainly React, PatternFly, the Apollo client, and the `foremanReact` modules of Foreman itself.

### Entry Points

Foreman loads [`webpack/global_index.js`](../webpack/global_index.js) on every page, because the engine registers it as a global JavaScript file. The file adds the plugin's [routes](../webpack/src/Router/routes.js) to Foreman's client-side router. Each route maps a `/foreman_openbolt/page_...` URL to a page component and requires the `execute_openbolt` permission.

A page request is handled in 2 steps:

1. Rails routes the URL to a page action of `TaskController`. The action renders Foreman's layout with an empty mount point.
2. Foreman's React application starts in the layout, matches the URL against the registered routes, and renders the page component. The application provides the router, the page layout, the toast notifications, and the Apollo client.

[`webpack/index.js`](../webpack/index.js) registers the `LaunchTask` and `TaskExecution` components in Foreman's component registry. The pages do not use the registry. The routes import the page components directly.

### Pages and Components

Each file in [`webpack/src/Pages/`](../webpack/src/Pages) wraps a component in Foreman's `PageLayout`. The components are in [`webpack/src/Components/`](../webpack/src/Components).

| Page | Component directory | Content |
|---|---|---|
| `/foreman_openbolt/page_launch_task` | [`LaunchTask/`](../webpack/src/Components/LaunchTask) | The launch form with the smart proxy, the task, the parameters, the options, and the targets. |
| `/foreman_openbolt/page_task_execution?job_id=<id>` | [`TaskExecution/`](../webpack/src/Components/TaskExecution) | The status of a job, its result, its log, and the buttons that run the task again. |
| `/foreman_openbolt/page_task_history` | [`TaskHistory/`](../webpack/src/Components/TaskHistory) | The paginated table of all jobs. |

[`common/`](../webpack/src/Components/common) contains the shared code. [`constants.js`](../webpack/src/Components/common/constants.js) defines the statuses, the polling interval, and the URLs of the pages and of the API routes. [`helpers.js`](../webpack/src/Components/common/helpers.js) contains the toast helper, the extraction of error messages, and the formatting functions.

The buttons that run a task again use the router's location state. The Task Execution page passes the smart proxy, the task name, the parameters, the targets, and the host groups of the job to the Launch Task page. The launch form fills its fields from that state. **Re-Run failed targets** passes only the targets whose result is not `success`.

### Requests

Most of the state and the requests are in hooks. Except for the GraphQL queries, the requests go through Foreman's `API` module, which adds the CSRF token of the page. The browser adds the session cookie. The table lists every request that the pages send.

| Code | Request | Purpose |
|---|---|---|
| [`useSmartProxies`](../webpack/src/Components/LaunchTask/hooks/useSmartProxies.js) | `GET /api/smart_proxies` with the search `feature=OpenBolt` | The smart proxies that can run tasks. |
| [`useTasksData`](../webpack/src/Components/LaunchTask/hooks/useTasksData.js) | `GET /api/v2/openbolt/smart_proxies/:smart_proxy_id/tasks`, `POST /api/v2/openbolt/smart_proxies/:smart_proxy_id/tasks/reload` | The tasks of the selected smart proxy with their metadata. |
| [`useOpenBoltOptions`](../webpack/src/Components/LaunchTask/hooks/useOpenBoltOptions.js) | `GET /api/v2/openbolt/smart_proxies/:smart_proxy_id/tasks/options` | The option metadata with the defaults. |
| [`HostSelector`](../webpack/src/Components/LaunchTask/HostSelector) | GraphQL queries for hosts and host groups, `GET /api/hosts` | The suggestions while the user types, and the host names for the selection. |
| [`LaunchTask`](../webpack/src/Components/LaunchTask/index.js) | `POST /api/v2/openbolt/launch/task` | The launch. [`buildLaunchPayload`](../webpack/src/Components/LaunchTask/helpers.js) defines the request body. |
| [`useJobPolling`](../webpack/src/Components/TaskExecution/hooks/useJobPolling.js) | `GET /api/v2/openbolt/jobs/:job_id/status`, `GET /api/v2/openbolt/jobs/:job_id/result` | The status every 5 seconds until the job is completed, then the result. |
| [`TaskHistory`](../webpack/src/Components/TaskHistory/index.js) | `GET /api/v2/openbolt/jobs` | A page of the job list. |

## The Smart Proxy Plugin

[`smart_proxy_openbolt`](https://github.com/overlookinfra/smart_proxy_openbolt) is a separate repository. This section summarizes the parts that the Foreman plugin depends on.

| File in `lib/smart_proxy_openbolt/` | Content |
|---|---|
| [`plugin.rb`](https://github.com/overlookinfra/smart_proxy_openbolt/blob/main/lib/smart_proxy_openbolt/plugin.rb) | The plugin registration and the settings with their defaults. |
| [`api.rb`](https://github.com/overlookinfra/smart_proxy_openbolt/blob/main/lib/smart_proxy_openbolt/api.rb) | The HTTP routes under `/openbolt`. |
| [`main.rb`](https://github.com/overlookinfra/smart_proxy_openbolt/blob/main/lib/smart_proxy_openbolt/main.rb) | The option definitions, the task discovery, the validation of launch requests, and the functions that run `bolt`. |
| [`executor.rb`](https://github.com/overlookinfra/smart_proxy_openbolt/blob/main/lib/smart_proxy_openbolt/executor.rb), [`job.rb`](https://github.com/overlookinfra/smart_proxy_openbolt/blob/main/lib/smart_proxy_openbolt/job.rb), [`task_job.rb`](https://github.com/overlookinfra/smart_proxy_openbolt/blob/main/lib/smart_proxy_openbolt/task_job.rb) | The job queue, the worker threads, and the `bolt task run` command line. |
| [`result.rb`](https://github.com/overlookinfra/smart_proxy_openbolt/blob/main/lib/smart_proxy_openbolt/result.rb) | The result format. |

The smart proxy plugin works as follows:

- **Task discovery.** The plugin runs `bolt task show` for the directory in its `environment_path` setting, and then again for every task to read the metadata. It keeps the task list in memory until a reload is requested.
- **Launch.** The plugin validates the task name, the parameters, the targets, and the options. It creates a job with a new UUID, adds the job to a thread pool, and returns the UUID as the job ID. The `workers` setting is the size of the thread pool.
- **Run.** A worker thread runs `bolt task run` with the task name, the targets, the options as flags, and the parameters as `key=value` arguments. The `concurrency` and `connect_timeout` settings are passed to the command as flags.
- **Result.** When the command exits, the plugin writes a JSON file with the job ID as its name to the directory in the `log_dir` setting. The file contains `command`, `status`, `value`, `log`, `message`, and `schema`. Foreman stores `value` in the `result` column.
- **Job state.** The job queue and the status of unfinished jobs exist only in memory. After a restart of the smart proxy, a job that had not finished is unknown to it.
- **Choria.** For the Choria transport, the plugin fills in a client configuration file, the TLS files, and the certname when the request does not contain them.

## Tests and Tooling

[Development](development.md) describes how to run the tests and the linters. This section describes where they are.

| Kind | Location | Environment |
|---|---|---|
| Ruby unit tests | [`test/unit/`](../test/unit) | A container with a Foreman source checkout, next to a PostgreSQL container. |
| JavaScript unit tests | `__tests__` directories in [`webpack/`](../webpack) | Jest in the same container. |
| Acceptance tests | [`test/acceptance/tests/`](../test/acceptance/tests) | Containers with a full Foreman install, a browser, and 2 SSH targets. |

- The Ruby unit tests inherit from `ForemanOpenbolt::PluginTestCase` in [`test/test_plugin_helper.rb`](../test/test_plugin_helper.rb). The factories are in [`test/unit/factories/`](../test/unit/factories).
- The mocks of the `foremanReact` modules for Jest are in [`webpack/__mocks__/`](../webpack/__mocks__).
- The acceptance tests directly in [`test/acceptance/tests/`](../test/acceptance/tests) operate the pages in a browser through Capybara and Selenium. Their base class is in [`acceptance_helper.rb`](../test/acceptance/acceptance_helper.rb).
- The acceptance tests in [`test/acceptance/tests/api/`](../test/acceptance/tests/api) call `/api/v2/openbolt`. Their base class is in [`api_acceptance_helper.rb`](../test/acceptance/api_acceptance_helper.rb).
- The acceptance environment installs both plugins from RPMs that the rake tasks build. The tasks that the tests run are in the fixture module under [`test/acceptance/fixtures/modules/`](../test/acceptance/fixtures/modules).

The rake tasks for development are in [`rakelib/`](../rakelib):

| File | Tasks |
|---|---|
| `lint.rake` | `lint`, `lint:ruby`, `lint:erb`, `lint:js`, and `lint:fix` |
| `unit.rake` | `test` and the tasks in the `test:unit` namespace |
| `acceptance.rake` | `acceptance` and the tasks in the `acceptance` namespace |
| `build.rake` | `build:gem`, `build:rpm`, and `build:deb` |
| `changelog.rake` | `changelog` |
| `backport.rake` | `backport`, which copies the package updates to the release branches of foreman-packaging |
| `versions.rake` | `versions:matrix` and `versions:update` |
| `rake_test.rake` | `test:rake`, which runs the tests of the rake task helpers in `test/rake/` |

The `FOREMAN_VERSION` environment variable selects the Foreman version for the unit tests and the acceptance tests.

The GitHub Actions workflows are in [`.github/workflows/`](../.github/workflows):

| Workflow | Runs | Content |
|---|---|---|
| `test.yml` | On pull requests and on pushes to `main` | The linters, a gem build, and the unit tests against several Foreman versions. |
| `acceptance.yml` | On request | The acceptance tests. |
| `build.yml` | On request | The RPM and DEB packages. |
| `prepare_release.yml`, `release.yml` | On request | The release. See [Releasing](releasing.md). |
| `update_versions.yml` | Daily and on request | A pull request that updates `test/foreman_versions.yml` and the foreman-tasks bound in the gemspec. The workflow also starts the acceptance tests on that pull request. |

## Where to Make Common Changes

### Add an OpenBolt Option

1. Add the option to `OPENBOLT_OPTIONS` in the smart proxy's `main.rb`. The key is the name of the `bolt` flag.
2. Add a setting with the name `openbolt_<option>` to [`engine.rb`](../lib/foreman_openbolt/engine.rb).
3. The launch form shows the option without a code change. [`ParameterField`](../webpack/src/Components/LaunchTask/ParameterField.js) renders a list of allowed values as a select, a boolean as a checkbox, and every other type as a text input.

### Add a Transport

1. Add the transport to `TRANSPORTS` in the smart proxy's `main.rb` and to the `:transport` list of every option that applies to it.
2. Add the transport to `TRANSPORTS` in [`engine.rb`](../lib/foreman_openbolt/engine.rb). That list contains the allowed values of the `openbolt_transport` setting.

### Add an Endpoint

1. Add the action with its apipie description to `OpenboltTasksController` or `OpenboltJobsController`. The rules in [Layers](#layers) describe what belongs in an action.
2. Add the route to [`config/routes.rb`](../config/routes.rb).
3. Add the action to the `execute_openbolt` permission in [`engine.rb`](../lib/foreman_openbolt/engine.rb).
4. If the action needs the smart proxy, add a method to [`ProxyAPI::Openbolt`](../lib/proxy_api/openbolt.rb) and a route to the smart proxy's `api.rb`.
5. If the React pages call the endpoint, add its URL to `ROUTES.API` in [`constants.js`](../webpack/src/Components/common/constants.js).
6. Describe the endpoint in [API](api.md).

### Add a Page

1. Add the page action to `TaskController`, its route to [`config/routes.rb`](../config/routes.rb), and the action to the `execute_openbolt` permission.
2. Add the page component to [`webpack/src/Pages/`](../webpack/src/Pages) and its route to [`routes.js`](../webpack/src/Router/routes.js).
3. If the page needs a menu entry, add it in [`engine.rb`](../lib/foreman_openbolt/engine.rb).

### Add a Field to the Job Data

1. Add a migration to [`db/migrate/`](../db/migrate).
2. Set the column in `create_from_execution!` or `update_from_proxy_result!` of [`TaskJob`](../app/models/foreman_openbolt/task_job.rb).
3. Add the field to `task_job_status` or `task_job_result` and to the apipie description in [`OpenboltJobsController`](../app/controllers/api/v2/openbolt_jobs_controller.rb).
4. Read the field in [`useJobPolling`](../webpack/src/Components/TaskExecution/hooks/useJobPolling.js) and display it in the components.
5. Describe the field in [API](api.md).

### Add a Job Status

1. Add the status to the smart proxy plugin, which is where the statuses come from.
2. Add it to `STATUSES` and to `COMPLETED_STATUSES` or `RUNNING_STATUSES` in [`TaskJob`](../app/models/foreman_openbolt/task_job.rb).
3. Add it to the status lists in [`constants.js`](../webpack/src/Components/common/constants.js).

## Follow-up Work

- Acceptance tests on Foreman develop. The plugin UI needs PatternFly 6 support, and the package builds need EL 10.

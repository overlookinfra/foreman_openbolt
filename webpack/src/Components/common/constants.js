// Match the actual string coming from smart_proxy_openbolt
export const STATUS = {
  SUCCESS: 'success',
  FAILURE: 'failure',
  EXCEPTION: 'exception',
  INVALID: 'invalid',
  RUNNING: 'running',
  PENDING: 'pending',
};
export const COMPLETED_STATUSES = [
  STATUS.SUCCESS,
  STATUS.FAILURE,
  STATUS.EXCEPTION,
  STATUS.INVALID,
];
export const RUNNING_STATUSES = [STATUS.RUNNING, STATUS.PENDING];
export const ERROR_STATUSES = [
  STATUS.FAILURE,
  STATUS.EXCEPTION,
  STATUS.INVALID,
];
export const SUCCESS_STATUSES = [STATUS.SUCCESS];

export const POLLING_CONFIG = {
  INTERVAL: 5000, // 5 seconds
};

export const ENCRYPTED_DEFAULT_PLACEHOLDER = '[Use saved encrypted default]';

export const ROUTES = {
  PAGES: {
    LAUNCH_TASK: '/foreman_openbolt/page_launch_task',
    TASK_EXECUTION: '/foreman_openbolt/page_task_execution',
  },
  API: {
    RELOAD_TASKS: proxyId =>
      `/api/v2/openbolt/smart_proxies/${proxyId}/tasks/reload`,
    FETCH_TASKS: proxyId => `/api/v2/openbolt/smart_proxies/${proxyId}/tasks`,
    FETCH_OPENBOLT_OPTIONS: proxyId =>
      `/api/v2/openbolt/smart_proxies/${proxyId}/tasks/options`,
    LAUNCH_TASK: '/api/v2/openbolt/launch/task',
    // The job ID comes from the address of the page, so it can contain
    // characters that would change the path.
    JOB_STATUS: jobId =>
      `/api/v2/openbolt/jobs/${encodeURIComponent(jobId)}/status`,
    JOB_RESULT: jobId =>
      `/api/v2/openbolt/jobs/${encodeURIComponent(jobId)}/result`,
    TASK_HISTORY: '/api/v2/openbolt/jobs',
  },
};

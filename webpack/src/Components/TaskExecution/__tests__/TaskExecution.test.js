import React from 'react';
import { render, screen, fireEvent } from '@testing-library/react';
import { Provider } from 'react-redux';
import { createStore } from 'redux';
import { MemoryRouter, Route } from 'react-router-dom';
import { API } from 'foremanReact/redux/API';
import TaskExecution from '../index';
import { ROUTES } from '../../common/constants';

const mockStore = createStore(() => ({}));

let currentLocation;

const renderWithProviders = (jobId = 'test-job-123') => {
  const initialEntry = jobId
    ? `/foreman_openbolt/page_task_execution?job_id=${jobId}`
    : '/foreman_openbolt/page_task_execution';

  // TaskExecution is mounted on its own route, as in Router/routes.js, so
  // navigating away unmounts it instead of triggering its missing job ID
  // redirect.
  return render(
    <Provider store={mockStore}>
      <MemoryRouter initialEntries={[initialEntry]}>
        <Route path={ROUTES.PAGES.TASK_EXECUTION}>
          <TaskExecution />
        </Route>
        <Route
          render={routeProps => {
            currentLocation = routeProps.location;
            return null;
          }}
        />
      </MemoryRouter>
    </Provider>
  );
};

const mockFinishedJob = (status, items) => {
  API.get
    .mockResolvedValueOnce({
      data: {
        status,
        name: 'test::task',
        targets: items.map(item => item.target),
        smart_proxy: { id: 1, name: 'proxy1' },
      },
    })
    .mockResolvedValueOnce({
      data: { command: 'bolt task run test::task', value: { items }, log: '' },
    });
};

afterEach(() => {
  jest.clearAllMocks();
});

describe('TaskExecution', () => {
  test('renders Run Another Task button', () => {
    API.get.mockReturnValue(new Promise(() => {}));
    renderWithProviders();
    expect(screen.getByText('Run Another Task')).toBeInTheDocument();
  });

  test('renders ExecutionDisplay with job details', () => {
    API.get.mockReturnValue(new Promise(() => {}));
    renderWithProviders();
    expect(screen.getByText('Execution Details')).toBeInTheDocument();
  });

  test('shows loading indicator while polling', () => {
    API.get.mockReturnValue(new Promise(() => {}));
    renderWithProviders();
    expect(screen.getByRole('status')).toBeInTheDocument();
  });

  test('returns null and redirects when job_id is missing', () => {
    const { container } = renderWithProviders(null);
    expect(container.innerHTML).toBe('');
    expect(currentLocation.pathname).toBe(ROUTES.PAGES.LAUNCH_TASK);
  });

  test('strips ANSI codes from log output when result is available', async () => {
    const statusData = {
      status: 'success',
      name: 'test::task',
      targets: ['host1'],
      submitted_at: '2026-01-01T00:00:00Z',
      completed_at: '2026-01-01T00:01:00Z',
      smart_proxy: { id: 1, name: 'proxy1' },
    };
    const resultData = {
      command: 'bolt task run test::task',
      value: { items: [] },
      log: '\u001b[32mSuccess\u001b[0m: Task completed',
    };

    API.get
      .mockResolvedValueOnce({ data: statusData })
      .mockResolvedValueOnce({ data: resultData });

    renderWithProviders();

    // Wait for result to render, then verify ANSI codes are stripped
    await screen.findByText('Result');
    // The log should contain the clean text without ANSI escape sequences
    expect(screen.getByText(/Success: Task completed/)).toBeInTheDocument();
    expect(screen.queryByText(/\[32m/)).not.toBeInTheDocument();
  });

  test('shows Re-Run Task but not Re-Run failed targets when every target succeeded', async () => {
    mockFinishedJob('success', [
      { target: 'host1', status: 'success' },
      { target: 'host2', status: 'success' },
    ]);

    renderWithProviders();

    await screen.findByText('Result');
    expect(screen.getByText('Re-Run Task')).toBeInTheDocument();
    expect(screen.queryByText('Re-Run failed targets')).not.toBeInTheDocument();
  });

  test('shows Re-Run failed targets when a target failed and opens the launch page with only the failed targets', async () => {
    mockFinishedJob('failure', [
      { target: 'host1', status: 'success' },
      { target: 'host2', status: 'failure' },
      { target: 'host3', status: 'failure' },
    ]);

    renderWithProviders();

    const rerunFailedButton = await screen.findByText('Re-Run failed targets');
    expect(rerunFailedButton).toBeInTheDocument();

    fireEvent.click(rerunFailedButton);
    expect(currentLocation.pathname).toBe(ROUTES.PAGES.LAUNCH_TASK);
    expect(currentLocation.state.targets).toEqual(['host2', 'host3']);
  });
});
